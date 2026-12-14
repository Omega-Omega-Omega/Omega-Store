//
//  CertificateProvisioningFlow.swift
//  SideStore
//
//  Created by Magesh K on 13/09/26.
//  Copyright © 2026 SideStore. All rights reserved.
//

@preconcurrency import UIKit
import Foundation
import SideSign

protocol CertificateProvisioningHandler: AnyObject, Sendable {
    @MainActor func recoverIdentity(reason: OmegaSigningReason, team: ALTTeam) async throws -> ALTCertificate?
    func resolveRevocation(certificates: [ALTX509Certificate], teamType: ALTTeamType) async throws -> RevokeDecision
    func confirmCertificateCreation(team: ALTTeam, replacing: [ALTX509Certificate]) async throws
    func resolveProvisioningError(_ error: Error) async -> ProvisioningErrorDecision
}

final class CertificateProvisioningFlow: @unchecked Sendable {
    weak var handler: CertificateProvisioningHandler?
    let allowRevocation: Bool
    let skipCertificateProvisioning: Bool
    private(set) var portalCertificates: [ALTX509Certificate]?

    init(handler: CertificateProvisioningHandler? = nil, skipCertificateProvisioning: Bool = false, allowRevocation: Bool = false) {
        self.allowRevocation = allowRevocation
        self.handler = handler
        self.skipCertificateProvisioning = skipCertificateProvisioning
    }

    func resolveCertificate(for team: ALTTeam) async throws -> ALTCertificate? {
        while true {
            try Task.checkCancellation()
            do {
                return try await self.performCertificateResolution(for: team)
            } catch is CancellationError {
                // Cancelling either consent screen must not enter the retry/skip path.
                throw OperationError.cancelled
            } catch {
                try Task.checkCancellation()
                guard let handler else { throw error }
                if let reason = OmegaSigningReason.recovery(for: error) {
                    return try await handler.recoverIdentity(reason: reason, team: team)
                }
                switch await handler.resolveProvisioningError(error) {
                case .retry: continue
                case .skip: return nil
                case .cancel: throw OperationError.cancelled
                }
            }
        }
    }

    private func performCertificateResolution(for team: ALTTeam) async throws -> ALTCertificate? {
        let activeCert = CertificateManager.shared.activeCertificate?.certificate
        let isCustomCert = activeCert?.data.map { data in
            let details = parseCertificate(derData: data)
            return !details.subject.contains(team.identifier) && !details.issuer.contains(team.identifier)
        } ?? false

        if skipCertificateProvisioning { return activeCert }
        if allowRevocation, isCustomCert, let activeCert, !activeCert.privateKey.isEmpty, activeCert.expiryDate > Date() {
            return activeCert
        }

        let certificate = try await self.fetchCertificate(for: team)
        try CertificateManager.shared.setActiveCertificate(certificate)
        try Task.checkCancellation()
        return certificate
    }

    func fetchPortalCertificates(for team: ALTTeam) async throws -> [ALTX509Certificate] {
        if let cached = self.portalCertificates { return cached }
        let fetched = try await DeveloperPortalProxy.shared.fetchCertificates(team: team)
        self.portalCertificates = fetched
        return fetched
    }

    private static func isDevelopmentIdentity(_ cert: ALTX509Certificate) -> Bool {
        // The two portal endpoints use different labels for the same certificate type.
        let labels = [cert.name, cert.certificateTypeName ?? "", cert.certificateType ?? ""]
        return labels.contains { label in
            let value = label.lowercased().replacingOccurrences(of: "_", with: " ")
                .replacingOccurrences(of: "-", with: " ")
            return ["apple development", "ios development", "ios app development", "iphone developer", "development"]
                .contains { value == $0 || value.hasPrefix($0 + ":") }
        }
    }

    private func fetchCertificate(for team: ALTTeam) async throws -> ALTCertificate {
        let portal = try await DeveloperPortalProxy.shared.fetchCertificates(team: team)
        self.portalCertificates = portal
        try Task.checkCancellation()

        let manager = CertificateManager.shared
        func verified(_ candidate: ALTCertificate?, developmentOnly: Bool = false) -> ALTCertificate? {
            guard var local = candidate, !local.privateKey.isEmpty, local.expiryDate > Date(),
                  local.x509.organizationalUnit == team.identifier,
                  let remote = portal.first(where: {
                      $0.serialNumber.caseInsensitiveCompare(local.serialNumber) == .orderedSame
                  }),
                  !developmentOnly || Self.isDevelopmentIdentity(remote) else { return nil }
            // In particular, an embedded PKCS#12 may deserialize with a different serial.
            if let remoteData = remote.data, remoteData != local.data { return nil }
            local.machineIdentifier = remote.machineIdentifier
            return local
        }

        if let active = verified(manager.activeCertificate?.certificate) { return active }

        let runningSerial = (Bundle.main.object(forInfoDictionaryKey: Bundle.Info.certificateID) as? String)
            ?? manager.getSigningCertificate(at: Bundle.Info.activeBundleURL)?.serialNumber
        if let serial = runningSerial,
           let remote = portal.first(where: { $0.serialNumber.caseInsensitiveCompare(serial) == .orderedSame }),
           let signer = verified(manager.getSignableCertificate(for: serial, fallbackPassword: remote.machineIdentifier)),
           signer.serialNumber.caseInsensitiveCompare(serial) == .orderedSame {
            return signer
        }

        // An imported identity can be present without having been made active yet.
        for local in manager.getAllLocalCertificates().sorted(by: { $0.expiryDate > $1.expiryDate }) {
            if let signer = verified(local, developmentOnly: true) { return signer }
        }

        // No interactive presenter means no authorization to modify portal certificates.
        guard let handler else { throw OperationError.cancelled }
        let candidates = portal.filter { Self.isDevelopmentIdentity($0) && $0.expiryDate > Date() }
        let runningListed = portal.contains {
            $0.expiryDate > Date() && $0.serialNumber.caseInsensitiveCompare(runningSerial ?? "") == .orderedSame
        }
        if !allowRevocation && OmegaSigningReason.preferExisting(
            personal: team.type == .free || team.type == .unknown,
            hasDevelopmentCertificate: !candidates.isEmpty, installedSignerListed: runningListed
        ) { throw OmegaSigningReason.existing }
        var replacing: [ALTX509Certificate] = []
        if allowRevocation && !candidates.isEmpty {
            try Task.checkCancellation()
            let decision = try await handler.resolveRevocation(certificates: candidates, teamType: team.type)
            if case .revokeSelected(let selected) = decision {
                let serials = Set(selected.map { $0.serialNumber })
                replacing = candidates.filter { serials.contains($0.serialNumber) }
                guard !replacing.isEmpty, replacing.count == serials.count else { throw OperationError.cancelled }
            }
        }

        // Always ask, including empty portal results, retries, and zero selected certificates.
        try Task.checkCancellation()
        try await handler.confirmCertificateCreation(team: team, replacing: replacing)
        for certificate in replacing {
            try Task.checkCancellation()
            guard try await DeveloperPortalProxy.shared.revokeCertificate(certificate, team: team) else {
                throw OperationError.invalidResponse(reason: "Apple did not confirm certificate revocation.")
            }
        }
        return try await requestCertificate(for: team)
    }

    private func requestCertificate(for team: ALTTeam) async throws -> ALTCertificate {
        let deviceName = await UIDevice.current.name
        try Task.checkCancellation()
        let issued = try await DeveloperPortalProxy.shared.createCertificate(machineName: "Omega Store – " + deviceName, team: team)

        // Preserve the returned signing identity even if the optional metadata refresh
        // fails. A retry must not request a second certificate merely to read metadata.
        self.portalCertificates = nil
        guard !Task.isCancelled,
              let refreshed = try? await DeveloperPortalProxy.shared.fetchCertificates(team: team) else { return issued }
        self.portalCertificates = refreshed
        guard let full = refreshed.first(where: {
            $0.serialNumber.caseInsensitiveCompare(issued.serialNumber) == .orderedSame
        }) else { return issued }
        return ALTCertificate(x509: full, privateKey: issued.privateKey)
    }
}
