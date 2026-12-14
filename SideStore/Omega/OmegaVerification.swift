import Foundation
import SideSign

/// Optional remote Anisette mode. The verification provider gets its own
/// app-generated identity. Never offer a local or another server's ADI record
/// to this service. The Apple Account flow is separate.
actor OmegaVerification {
    static let shared = OmegaVerification()
    static let host = "mac-ani.jkcoxson.com"
    static let setting = "omega.useLoaderVerification"
    private let provider = AnisetteDataManager()
    private var inFlight: Task<ALTAnisetteData, Error>?

    func fetch() async throws -> ALTAnisetteData {
        if let inFlight { return try await inFlight.value }
        let task = Task<ALTAnisetteData, Error> {
            let keychain = Keychain.shared
            let identifier = keychain.verificationID.flatMap(UUID.init(uuidString:)) ?? UUID()
            keychain.verificationID = identifier.uuidString
            guard keychain.verificationID == identifier.uuidString else { throw Failure.keychain }
            let stored = keychain.verificationData
            var headers = await AnisetteConfigManager.shared.makeRequestHeaders()
            // Use the mac-ani AuthKit conventions with the version supported
            // by the pinned AnisetteKit release. Keep custom device IDs local.
            headers.clientInfo = "<MacBookPro13,3> <Mac OS X;26.6;25F84> <com.apple.AuthKit/1 (com.apple.akd/1.0)>"
            headers.userAgent = "akd/1.0 CFNetwork/811.5.4 Darwin/16.7.0"
            headers.deviceID = nil
            headers.localUserID = nil
            headers.serialNumber = nil
            headers.routingInfo = nil
            let (result, blob) = try await provider.fetchAnisetteData(
                mode: .remote(server: URL(string: "https://" + Self.host)!),
                identifier: identifier, existingAdiBlob: stored, headers: headers
            )
            if let blob, !blob.isEmpty { keychain.verificationData = blob }
            guard keychain.verificationData?.isEmpty == false else { throw Failure.keychain }
            return result
        }
        inFlight = task
        defer { inFlight = nil }
        return try await task.value
    }

    enum Failure: LocalizedError {
        case keychain
        var errorDescription: String? { "Unlock the device to save the verification session, then try again." }
    }
}
