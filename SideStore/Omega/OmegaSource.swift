import CoreData
import Foundation

/// The bundled snapshot is a regular subscription from the first launch.
/// Once removed in Sources it stays removed, including across app updates.
enum OmegaSource {
    private static let key = "omega.source.added"
    static func installed(in context: NSManagedObjectContext) -> Bool {
        guard let id = try? Source.sourceID(from: OmegaRenewPolicy.feed) else { return false }
        return Source.first(satisfying: NSPredicate(format: "%K == %@", #keyPath(Source.identifier), id), in: context) != nil
    }

    static func seedIfNeeded() async {
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        let db = DatabaseManager.shared.persistentContainer.newBackgroundContext()
        await db.perform {
            do {
                if !installed(in: db) {
                    guard let file = Bundle.main.url(forResource: "omega-apps", withExtension: "json") else { return }
                    let decoder = JSONDecoder()
                    decoder.managedObjectContext = db
                    decoder.sourceURL = OmegaRenewPolicy.feed
                    decoder.dateDecodingStrategy = .custom { decoder in
                        let container = try decoder.singleValueContainer()
                        let text = try container.decode(String.self)
                        let format = ISO8601DateFormatter()
                        if let date = format.date(from: text) { return date }
                        format.formatOptions = [.withFullDate]
                        if let date = format.date(from: text) { return date }
                        throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid release date")
                    }
                    let source = try decoder.decode(Source.self, from: Data(contentsOf: file))
                    guard source.name == "Omega Apps", source.sourceURL == OmegaRenewPolicy.feed else {
                        db.rollback()
                        return
                    }
                    try db.save()
                }
                UserDefaults.standard.set(true, forKey: key)
            } catch {
                db.rollback()
                debugLog("Could not load the bundled Omega Apps subscription.")
            }
        }
    }
}
