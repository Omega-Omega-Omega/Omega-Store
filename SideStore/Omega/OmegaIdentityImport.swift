import Foundation
import Security
import SideSign
import CodeSignKit

/// Validates a single identity chosen in Files. This route never requests,
/// replaces or revokes certificates on Apple's developer portal.
@MainActor
enum OmegaIdentityImport {
    private enum Failure: LocalizedError {
        case file, password, unsupported, invalid, team, portal, unlisted, persistence, busy

        var errorDescription: String? {
            switch self {
            case .file: return "Choose a .p12 file containing one Apple Development identity and its signing key."
            case .password: return "The identity couldn’t be opened. Check the .p12 password and file."
            case .unsupported: return "Choose an RSA Apple Development identity that can be imported on this iPhone or iPad."
            case .invalid: return "This identity has expired, is not yet valid, or its signing key doesn’t match the certificate."
            case .team: return "Sign in with the team that installed Omega Store and choose a development identity from that team."
            case .portal: return "Couldn’t verify this identity with Apple. Check your connection and sign-in, then try again."
            case .unlisted: return "Apple didn’t return a matching active development certificate for this team."
            case .persistence: return "Couldn’t verify the identity in this device’s Keychain. Unlock the device and try again."
            case .busy: return "An identity import is already in progress."
            }
        }
    }

    private static var importing = false

    static func activate(_ data: Data, password: String, team: ALTTeam) async throws {
        guard !importing else { throw Failure.busy }
        importing = true
        defer { importing = false }
        let teamID = team.identifier
        guard let profile = try? ALTProvisioningProfile(fileURL: Bundle.main.provisioningProfileURL),
              OmegaIdentityRules.installed(team: teamID, active: Bundle.Info.activeBundleIdentifier,
                                           profileID: profile.bundleIdentifier, profileTeam: profile.teamIdentifier,
                                           applicationID: profile.entitlements["application-identifier"] as? String)
        else { throw Failure.team }

        try await requireCurrentTeam(teamID)
        try Task.checkCancellation()
        let imported = try await Task.detached(priority: .userInitiated) {
            try decode(data, password: password)
        }.value
        try Task.checkCancellation()
        guard imported.x509.organizationalUnit == teamID else { throw Failure.team }
        guard usable(imported, teamID: teamID) else { throw Failure.invalid }
        // A different active development certificate from this same team
        // can authorize new profiles. Its DER must come back from Apple.
        let portal: [ALTX509Certificate]
        do { portal = try await DeveloperPortalProxy.shared.fetchCertificates(team: team) }
        catch { throw Failure.portal }
        try Task.checkCancellation()
        guard let der = imported.data,
              let remote = portal.first(where: {
                  OmegaIdentityRules.authorized(candidate: der, serial: imported.serialNumber,
                      portal: $0.data, portalSerial: $0.serialNumber, status: $0.status,
                      types: [$0.certificateType, $0.certificateTypeName],
                      pinned: matchesLocalSigner(imported))
              }) else { throw Failure.unlisted }

        try await requireCurrentTeam(teamID)
        try Task.checkCancellation()
        var candidate = imported
        candidate.machineIdentifier = remote.machineIdentifier
        let manager = CertificateManager.shared
        let previous = manager.activeCertificate?.certificate
        do { try manager.setActiveCertificate(candidate) }
        catch { throw Failure.persistence }
        guard let stored = try? manager.loadActiveCertificate(),
              stored.certificate.data == der, usable(stored.certificate, teamID: teamID) else {
            try? manager.setActiveCertificate(previous)
            throw Failure.persistence
        }
    }

    private static func requireCurrentTeam(_ teamID: String) async throws {
        guard AuthManager.shared.isAuthenticated,
              let team = try? await AuthManager.shared.getAuthenticatedTeam(),
              team.identifier == teamID else { throw Failure.team }
    }

    /// Offline readiness check. A portal lookup and profile validation still
    /// occur in the signing pipeline before any installation.
    static func usable(_ cert: ALTCertificate, teamID: String) -> Bool {
        guard OmegaIdentityRules.development(name: cert.x509.commonName, unit: cert.x509.organizationalUnit,
                                             team: teamID, start: cert.x509.notBefore, end: cert.x509.notAfter),
              let der = cert.data, let leaf = SecCertificateCreateWithData(nil, der as CFData),
              let expected = SecCertificateCopyKey(leaf),
              let key = signingKey(cert.privateKey), let actual = SecKeyCopyPublicKey(key),
              let actualBytes = SecKeyCopyExternalRepresentation(actual, nil) as Data?,
              let expectedBytes = SecKeyCopyExternalRepresentation(expected, nil) as Data? else { return false }
        return actualBytes == expectedBytes && SecKeyGetBlockSize(expected) >= 256
    }

    static func matchesLocalSigner(_ cert: ALTCertificate) -> Bool {
        guard let der = cert.data, !der.isEmpty else { return false }
        return der == installedSigner
    }

    // Only public certificate bytes are cached. A profile listing multiple
    // developers alone cannot identify the signer of the running executable.
    private static let installedSigner: Data? = {
        guard let profile = try? ALTProvisioningProfile(fileURL: Bundle.main.provisioningProfileURL) else { return nil }
        let permitted = profile.certificates.compactMap(\.data)
        let chain = Bundle.main.executableURL.flatMap { try? MachOParser(url: $0).certificates() } ?? []
        return OmegaIdentityRules.signer(permitted: permitted, chain: chain)
    }()

    /// KeyStore accepts PKCS#1, PKCS#8 and PEM. Security expects the inner
    /// PKCS#1 RSA key, including when reloading a legacy Keychain record.
    nonisolated static func signingKey(_ bytes: Data) -> SecKey? {
        guard (1...65536).contains(bytes.count),
              let der = SideSign.CertificateParser.extractDER(bytes, boundaryKeyword: "PRIVATE KEY") else { return nil }
        let attributes = [kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
                          kSecAttrKeyClass as String: kSecAttrKeyClassPrivate] as CFDictionary
        if let key = SecKeyCreateWithData(der as CFData, attributes, nil) { return key }
        guard let wrapper = ASN1Helper.parseTLV(from: der), wrapper.tag == 0x30, wrapper.totalLength == der.count else { return nil }
        let fields = ASN1Helper.parseSequenceChildren(from: wrapper.value)
        guard fields.count >= 3, fields[0].tag == 0x02, fields[1].tag == 0x30, fields[2].tag == 0x04,
              ASN1Helper.parseSequenceChildren(from: fields[1].value).first?.rawDER == ASN1Helper.oidRsaEncryption else { return nil }
        return SecKeyCreateWithData(fields[2].value as CFData, attributes, nil)
    }

    nonisolated private static func decode(_ data: Data, password: String) throws -> ALTCertificate {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        guard !ProcessInfo.processInfo.isiOSAppOnMac else { throw Failure.unsupported }
        guard (1...4_194_304).contains(data.count) else { throw Failure.file }
        let options = [kSecImportExportPassphrase as String: password] as CFDictionary
        var items: CFArray?
        let result = SecPKCS12Import(data as CFData, options, &items)
        guard result == errSecSuccess else { throw Failure.password }
        guard let entries = items as? [[String: Any]], entries.count == 1,
              let object = entries[0][kSecImportItemIdentity as String],
              CFGetTypeID(object as CFTypeRef) == SecIdentityGetTypeID() else { throw Failure.file }
        let identity = object as! SecIdentity
        var leaf: SecCertificate?
        var key: SecKey?
        guard SecIdentityCopyCertificate(identity, &leaf) == errSecSuccess, let leaf,
              SecIdentityCopyPrivateKey(identity, &key) == errSecSuccess, let key,
              let publicKey = SecCertificateCopyKey(leaf),
              let certificate = ALTX509Certificate(der: SecCertificateCopyData(leaf) as Data)
        else { throw Failure.file }
        guard SecKeyIsAlgorithmSupported(key, .sign, .rsaSignatureMessagePKCS1v15SHA256) else { throw Failure.unsupported }
        guard OmegaIdentityRules.provePair(key, publicKey) else { throw Failure.invalid }

        // Only the identity returned by this import is converted to SideSign's
        // in-memory RSA format. The file password is never retained.
        guard let bytes = SecKeyCopyExternalRepresentation(key, nil) as Data? else { throw Failure.unsupported }
        return ALTCertificate(certificate: certificate, privateKey: bytes)
        #else
        throw Failure.unsupported
        #endif
    }
}

/// Pure identity checks shared with the offline test suite.
enum OmegaIdentityRules {
    static func installed(team: String, active: String, profileID: String, profileTeam: String, applicationID: String?) -> Bool {
        !team.isEmpty && profileTeam == team && active == "com.omega.store." + team &&
        profileID == active && applicationID == team + "." + active
    }

    static func development(name: String?, unit: String?, team: String, start: Date?, end: Date?, now: Date = Date()) -> Bool {
        guard !team.isEmpty, unit == team, let start, let end, start <= now, now < end,
              let name = name?.lowercased() else { return false }
        return ["apple development:", "iphone developer:", "ios development:"].contains(where: name.hasPrefix)
    }

    static func signer(permitted: [Data], chain: [Data]) -> Data? {
        let allowed = Set(permitted.filter { !$0.isEmpty })
        let matches = chain.isEmpty ? allowed : allowed.intersection(chain)
        return matches.count == 1 ? matches.first : nil
    }

    static func authorized(candidate: Data, serial: String, portal: Data?, portalSerial: String,
                           status: String?, types: [String?], pinned: @autoclosure () -> Bool) -> Bool {
        guard !candidate.isEmpty, !serial.isEmpty,
              serial.caseInsensitiveCompare(portalSerial) == .orderedSame else { return false }
        if let status, !status.isEmpty, !["ACTIVE", "ISSUED", "VALID", "ENABLED"].contains(status.uppercased()) { return false }
        let labels = types.compactMap { $0?.lowercased().replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ") }.filter { !$0.isEmpty }
        let allowed = ["apple development", "ios development", "ios app development", "iphone developer", "development"]
        guard labels.isEmpty || labels.contains(where: allowed.contains) else { return false }
        if let portal, !portal.isEmpty { return candidate == portal }
        return pinned()
    }

    static func provePair(_ key: SecKey, _ publicKey: SecKey) -> Bool {
        let algorithm = SecKeyAlgorithm.rsaSignatureMessagePKCS1v15SHA256
        guard SecKeyGetBlockSize(publicKey) >= 256,
              SecKeyIsAlgorithmSupported(key, .sign, algorithm),
              SecKeyIsAlgorithmSupported(publicKey, .verify, algorithm) else { return false }
        var nonce = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, nonce.count, &nonce) == errSecSuccess else { return false }
        let message = Data(nonce) as CFData
        guard let proof = SecKeyCreateSignature(key, algorithm, message, nil) else { return false }
        return SecKeyVerifySignature(publicKey, algorithm, message, proof, nil)
    }
}
