//
//  CertificateManager.swift
//  SideStore
//
//  Created by Magesh K on 1/8/26.
//  Copyright © 2026 SideStore. All rights reserved.
//

import Foundation
import Security
private import KeychainAccess
import SideSign
import CodeSignKit

public struct ActiveSigningCertificate: Sendable {
    public let certificate: ALTCertificate
    public let p12Data: Data
    public let password: String?
    
    public var serialNumber: String {
        certificate.serialNumber
    }

    fileprivate init(certificate: ALTCertificate, p12Data: Data, password: String?) {
        self.certificate = certificate
        self.p12Data = p12Data
        self.password = password
    }
}

public final class CertificateManager: @unchecked Sendable {
    public static let shared = CertificateManager()
    
    private let serialsKey = "importedCertificateSerials"
    private let metadataPrefix = "certMetadata_"
    
    // Match the existing Keychain service and migration. The convenience
    // subscripts discard errors, which makes a failed read look like an empty slot.
    private let items = KeychainAccess.Keychain(service: Bundle.Info.appbundleIdentifier)
        .accessibility(.afterFirstUnlockThisDeviceOnly)
        .synchronizable(false)
    private let activeKey = "signingCertificate"
    private let passwordKey = "signingCertificatePassword"
    private let lock = NSRecursiveLock()
    private var cachedActive: ActiveSigningCertificate?
    public var activeCertificate: ActiveSigningCertificate? { lock.withLock { cachedActive } }

    private init() {
        _ = Keychain.shared // Run the existing legacy migration first.
        _ = try? loadActiveCertificate()
    }

    private enum Failure: LocalizedError {
        case invalid, storage, rollback

        var errorDescription: String? {
            switch self {
            case .invalid: return "The signing key and certificate couldn’t be verified."
            case .storage: return "Couldn’t save or verify the signing identity in Keychain. Unlock the device and try again."
            case .rollback: return "Keychain couldn’t restore the previous identity. Unlock the device and check App Signing & Entitlements."
            }
        }
    }

    private func read(_ key: String) throws -> Data? {
        try items.getData(key, ignoringAttributeSynchronizable: false)
    }

    private func write(_ value: Data?, to key: String) throws {
        if let value {
            try items.set(value, key: key, ignoringAttributeSynchronizable: false)
        } else {
            try items.remove(key, ignoringAttributeSynchronizable: false)
        }
    }

    // Call with the lock held. Snapshot all slots before the first change.
    // Verify writes even when a Keychain API silently returns success.
    private func commit(_ changes: [(key: String, value: Data?)], verify: () throws -> Void = {}) throws {
        let before = try changes.map { try read($0.key) }
        var touched: [Int] = []
        do {
            for (index, change) in changes.enumerated() where change.value != before[index] {
                touched.append(index)
                try write(change.value, to: change.key)
            }
            for change in changes {
                guard try read(change.key) == change.value else { throw Failure.storage }
            }
            try verify()
        } catch {
            var restored = true
            for index in touched.reversed() {
                let key = changes[index].key
                do {
                    try write(before[index], to: key)
                    if try read(key) != before[index] { restored = false }
                } catch {
                    // An error may have occurred before the original write.
                    do { if try read(key) != before[index] { restored = false } }
                    catch { restored = false }
                }
            }
            guard restored else {
                cachedActive = nil
                throw Failure.rollback
            }
            throw Failure.storage
        }
    }

    private static func matches(_ serial: String, _ target: String) -> Bool {
        !serial.isEmpty && serial.caseInsensitiveCompare(target) == .orderedSame
    }

    private static func identity(_ data: Data, password: String?, serial: String = "") -> ALTCertificate? {
        guard let cert = try? parse(data, password: password), !cert.serialNumber.isEmpty,
              serial.isEmpty || matches(cert.serialNumber, serial),
              hasMatchingKey(cert) else { return nil }
        return cert
    }

    private static func hasMatchingKey(_ cert: ALTCertificate) -> Bool {
        guard let der = cert.data, let leaf = SecCertificateCreateWithData(nil, der as CFData),
              let publicKey = SecCertificateCopyKey(leaf),
              let key = OmegaIdentityImport.signingKey(cert.privateKey) else { return false }
        return OmegaIdentityRules.provePair(key, publicKey)
    }

    public static func parse(_ data: Data, password: String?) throws -> ALTCertificate {
        if let password = password {
            return try ALTCertificate(p12Data: data, password: password)
        } else {
            return try ALTCertificate(p12Data: data)
        }
    }

    public static func convert(_ cert: ALTCertificate, password: String?) throws -> Data {
        if let password = password {
            return try cert.encryptedP12Data(password: password)
        } else {
            return try cert.unencryptedP12Data()
        }
    }

    // MARK: - Active Keychain Certificate Encapsulation
    
    private func readActive() throws -> ActiveSigningCertificate? {
        guard let data = try read(activeKey) else { return nil }
        let password = try items.getString(passwordKey, ignoringAttributeSynchronizable: false)
        guard var cert = Self.identity(data, password: password) else { throw Failure.invalid }
        restoreMetadata(&cert)
        return ActiveSigningCertificate(certificate: cert, p12Data: data, password: password)
    }

    @discardableResult
    public func loadActiveCertificate() throws -> ActiveSigningCertificate? {
        try lock.withLock {
            do {
                cachedActive = try readActive()
                return cachedActive
            } catch {
                cachedActive = nil
                throw error
            }
        }
    }

    public func getPassword(for cert: ALTCertificate) -> String? {
        return cert.serialNumber
    }

    public func getPassword(for serialNumber: String) -> String? {
        return serialNumber
    }

    public func setActiveCertificate(_ cert: ALTCertificate?) throws {
        try lock.withLock {
            if let cert {
                try persist(cert, activate: true)
            } else {
                try commit([(activeKey, nil), (passwordKey, nil),
                            ("signingCertificatePrivateKey", nil), ("signingCertificateSerialNumber", nil)])
                cachedActive = nil
            }
        }
    }

    public func clearActiveCertificate() {
        lock.withLock {
            cachedActive = nil
            Keychain.shared.clearCertificates()
        }
    }

    // MARK: - Certificate Encoding Helpers
    
    public var activeSigningCertificateBase64Encoded: String? {
        guard let data = activeCertificate?.p12Data else { return nil }
        let base64 = data.base64EncodedString()
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: ";/?:@&=+$, ")
        return base64.addingPercentEncoding(withAllowedCharacters: allowed)
    }

    private func persist(_ cert: ALTCertificate, activate: Bool) throws {
        let serial = cert.serialNumber
        guard !serial.isEmpty, let der = cert.data, Self.hasMatchingKey(cert) else { throw Failure.invalid }
        let slot = "importedCert_" + serial
        // The serial is retained for legacy readers. CodeSignKit can produce an
        // unencrypted archive, so only the nonsyncing, device-only Keychain stores it.
        let password = getPassword(for: cert)
        let archive: Data
        if let existing = try read(slot),
           Self.identity(existing, password: password, serial: serial)?.data == der {
            archive = existing
        } else {
            archive = try Self.convert(cert, password: password)
            guard Self.identity(archive, password: password, serial: serial)?.data == der else {
                throw Failure.invalid
            }
        }

        var changes: [(key: String, value: Data?)] = []
        if activate {
            changes = [(activeKey, archive), (passwordKey, password.map { Data($0.utf8) })]
        }
        changes.append((slot, archive))
        var verified: ActiveSigningCertificate?
        try commit(changes) {
            if activate {
                guard let result = try readActive(), result.certificate.data == der,
                      Self.matches(result.serialNumber, serial) else { throw Failure.storage }
                verified = result
            }
        }
        remember(cert.x509)
        if let verified {
            var installed = verified.certificate
            installed.certificate = cert.x509
            cachedActive = ActiveSigningCertificate(certificate: installed, p12Data: archive, password: password)
        }
    }

    public func saveCertificate(_ cert: ALTCertificate) {
        do { try lock.withLock { try persist(cert, activate: false) } }
        catch { debugLog("[CertificateManager] Couldn’t save signing identity.") }
    }

    public func saveX509Certificate(_ x509: ALTX509Certificate) {
        guard !x509.serialNumber.isEmpty, let der = x509.data, !der.isEmpty else { return }
        let slot = "importedCert_" + x509.serialNumber
        do {
            try lock.withLock {
                // Both DER and PKCS#12 can start with an ASN.1 sequence. Never
                // replace an occupied slot, even if it cannot be decoded today.
                if try read(slot) == nil { try commit([(slot, der)]) }
                remember(x509)
            }
        } catch { debugLog("[CertificateManager] Couldn’t cache public certificate.") }
    }

    private func remember(_ x509: ALTX509Certificate) {
        let serial = x509.serialNumber
        var serials = getImportedCertificateSerials()
        if !serials.contains(serial) {
            serials.append(serial)
            setImportedCertificateSerials(serials)
        }
        var metadata = getCertificateMetadata(for: serial) ?? [:]
        metadata["name"] = x509.name
        metadata["serialNumber"] = serial
        if let value = x509.machineIdentifier { metadata["machineIdentifier"] = value }
        if let value = x509.machineName { metadata["machineName"] = value }
        if let value = x509.requesterEmail { metadata["requesterEmail"] = value }
        setCertificateMetadata(metadata, for: serial)
    }

    private func restoreMetadata(_ cert: inout ALTCertificate) {
        guard let metadata = getCertificateMetadata(for: cert.serialNumber) else { return }
        cert.machineIdentifier = metadata["machineIdentifier"]
        cert.machineName = metadata["machineName"]
        cert.requesterEmail = metadata["requesterEmail"]
    }

    public func getLocalCertificate(serialNumber: String) -> ALTCertificate? {
        lock.withLock {
            guard !serialNumber.isEmpty else { return nil }
            if let active = cachedActive, Self.matches(active.serialNumber, serialNumber) {
                return active.certificate
            }
            let serial = getImportedCertificateSerials().first { Self.matches($0, serialNumber) } ?? serialNumber
            guard let data = try? read("importedCert_" + serial),
                  var cert = Self.identity(data, password: getPassword(for: serial), serial: serial) else { return nil }
            restoreMetadata(&cert)
            return cert
        }
    }

    public func getLocalX509Certificate(serialNumber: String) -> ALTX509Certificate? {
        lock.withLock {
            if let cert = getLocalCertificate(serialNumber: serialNumber) { return cert.x509 }
            let serial = getImportedCertificateSerials().first { Self.matches($0, serialNumber) } ?? serialNumber
            guard !serial.isEmpty, let data = try? read("importedCert_" + serial),
                  var x509 = ALTX509Certificate(data: data) ?? (try? Self.parse(data, password: getPassword(for: serial)))?.x509,
                  Self.matches(x509.serialNumber, serial) else { return nil }
            if let metadata = getCertificateMetadata(for: serial) {
                x509.machineIdentifier = metadata["machineIdentifier"]
                x509.machineName = metadata["machineName"]
                x509.requesterEmail = metadata["requesterEmail"]
            }
            return x509
        }
    }

    public func getAllLocalCertificates() -> [ALTCertificate] {
        let serials = getImportedCertificateSerials()
        var certs: [ALTCertificate] = []
        for serial in serials {
            if let cert = getLocalCertificate(serialNumber: serial) {
                certs.append(cert)
            }
        }
        return certs
    }

    public func getAllLocalX509Certificates() -> [ALTX509Certificate] {
        let serials = getImportedCertificateSerials()
        var certs: [ALTX509Certificate] = []
        for serial in serials {
            if let x509 = getLocalX509Certificate(serialNumber: serial) {
                certs.append(x509)
            }
        }
        return certs
    }
    
    public func deleteCertificate(serialNumber: String) {
        lock.lock()
        defer { lock.unlock() }
        if self.activeCertificate?.serialNumber == serialNumber {
            clearActiveCertificate()
        }
        Keychain.shared[certificateSerial: serialNumber] = nil
        setCertificateMetadata(nil, for: serialNumber)
        var serials = getImportedCertificateSerials()
        serials.removeAll { $0 == serialNumber }
        setImportedCertificateSerials(serials)
    }

    public func getSignableCertificate(for serialNumber: String = "", fallbackPassword: String? = nil) -> ALTCertificate? {
        lock.withLock {
            getLocalCertificate(serialNumber: serialNumber)
                ?? loadEmbeddedCertificate(for: serialNumber, fallbackPassword: fallbackPassword)
        }
    }

    private func loadEmbeddedCertificate(for serialNumber: String, fallbackPassword: String?) -> ALTCertificate? {
        guard let data = try? Data(contentsOf: Bundle.main.certificateURL) else { return nil }
        let passwords = [serialNumber, fallbackPassword, cachedActive?.serialNumber,
                         cachedActive?.certificate.machineIdentifier, cachedActive?.password,
                         Keychain.shared.signingCertificatePassword, nil]
        var tried = Set<String>()
        for password in passwords where tried.insert(password ?? "").inserted {
            if let cert = Self.identity(data, password: password, serial: serialNumber) { return cert }
        }
        return nil
    }

    public func getSigningCertificate(at url: URL) -> ALTX509Certificate? {
        let executable = url.pathExtension == "app" ? ALTApplication(fileURL: url)?.executableURL : url
        guard let executable, let parser = try? MachOParser(url: executable) else { return nil }
        for cert in parser.x509Certificates() {
            guard let der = cert.data else { continue }
            let subject = parseCertificate(derData: der).subject
            if !subject.contains("Root") && !subject.contains("Authority") && !subject.contains("Relations") {
                return cert
            }
        }
        return nil
    }

    public func getSigningCertificate(for app: InstalledAppProtocol) -> ALTX509Certificate? {
        if app.resignedBundleIdentifier.isAltStoreAppID || app.bundleIdentifier.isAltStoreAppID {
            return getSigningCertificate(at: Bundle.Info.activeBundleURL)
        }
        guard let der = try? Data(contentsOf: app.signingCertificateURL) else { return nil }
        return ALTX509Certificate(data: der)
    }

    public func isCertificateLocallyCached(serialNumber: String) -> Bool {
        if let activeCert = self.activeCertificate, activeCert.serialNumber == serialNumber {
            return true
        }
        return getImportedCertificateSerials().contains(serialNumber)
    }
}

// MARK: - Private Domain Persistence Boundary Extension

private extension CertificateManager {
    func getImportedCertificateSerials() -> [String] {
        return UserDefaults.standard.stringArray(forKey: serialsKey) ?? []
    }
    
    func setImportedCertificateSerials(_ serials: [String]) {
        UserDefaults.standard.set(serials, forKey: serialsKey)
    }
    
    func getCertificateMetadata(for serial: String) -> [String: String]? {
        return UserDefaults.standard.dictionary(forKey: metadataPrefix + serial) as? [String: String]
    }
    
    func setCertificateMetadata(_ metadata: [String: String]?, for serial: String) {
        if let metadata = metadata {
            UserDefaults.standard.set(metadata, forKey: metadataPrefix + serial)
        } else {
            UserDefaults.standard.removeObject(forKey: metadataPrefix + serial)
        }
    }
}
