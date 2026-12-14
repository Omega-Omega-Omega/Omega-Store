import SwiftUI
import UIKit
import UserNotifications
import CoreData

extension Notification.Name {
    static let omegaOpenRenewal = Notification.Name("com.omega.store.openRenewal")
}

@MainActor
final class OmegaRenewal: ObservableObject {
    static let shared = OmegaRenewal()
    static let category = "omega.renew.store"
    static let alertsKey = "omega.renew.alerts"
    static let includeAppsKey = "omega.renew.includeApps"
    private static let lastAttemptKey = "omega.renew.attempt"
    private static let attemptsKey = "omega.renew.attemptsByApp"
    private static let statusKey = "omega.renew.status"

    @Published private(set) var running = false
    @Published private(set) var expiry: Date?
    @Published private(set) var status = UserDefaults.standard.string(forKey: statusKey)
    @Published private(set) var lastAttempt = UserDefaults.standard.object(forKey: lastAttemptKey) as? Date
    @Published private(set) var notifications = UNAuthorizationStatus.notDetermined
    private var scheduleGeneration = 0
    private var alertWriter: Task<Void, Never>?
    @Published private(set) var alertFailure: String?
    var pendingReview = false

    static func registerNotifications() {
        let action = UNNotificationAction(identifier: "omega.review", title: "Review Renewal", options: .foreground)
        let options = UNNotificationCategory(identifier: category, actions: [action], intentIdentifiers: [], options: [])
        UNUserNotificationCenter.current().setNotificationCategories([options])
    }

    private func deadline(_ app: InstalledApp) -> Date {
        OmegaRenewPolicy.deadline(app.expirationDate, extensions: app.appExtensions.map(\.expirationDate))
    }

    func load() async {
        notifications = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        // AppDelegate owns database migration and startup.
        guard DatabaseManager.shared.isStarted else { return }
        let db = DatabaseManager.shared.viewContext
        expiry = InstalledApp.fetchAltStore(in: db).map(deadline)
    }

    func foreground() async {
        await load()
        if let expiry { await schedule(for: expiry) }
        _ = await renew(manual: false)
    }

    func setAlerts(_ enabled: Bool) async {
        if enabled, notifications == .notDetermined {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        }
        await load()
        UserDefaults.standard.set(enabled && notifications == .authorized, forKey: Self.alertsKey)
        if let expiry { await schedule(for: expiry) }
    }

    func schedule(for date: Date) async {
        scheduleGeneration += 1
        let ticket = scheduleGeneration
        // A foreground event and a successful background renewal can overlap.
        // Finish any in-flight add before replacing its identifiers, even on opt-out.
        let previous = alertWriter
        let task = Task { @MainActor in
            await previous?.value
            guard scheduleGeneration == ticket else { return }
            await writeAlerts(for: date, ticket: ticket)
        }
        alertWriter = task
        await task.value
        if ticket == scheduleGeneration { alertWriter = nil }
    }

    private func writeAlerts(for date: Date, ticket: Int) async {
        let center = UNUserNotificationCenter.current()
        let permission = await center.notificationSettings().authorizationStatus
        guard scheduleGeneration == ticket else { return }
        expiry = date
        notifications = permission
        alertFailure = nil
        let prefix = AppManager.expirationWarningNotificationID + "."
        let reminders = OmegaRenewPolicy.reminders(
            expiry: date, now: Date(),
            enabled: permission == .authorized && UserDefaults.standard.bool(forKey: Self.alertsKey)
        )
        // New requests replace old requests with matching IDs. Avoid briefly
        // removing valid future notifications on every foreground transition.
        let desired = Set(reminders.map(\.key))
        let obsolete = OmegaRenewPolicy.alertKeys.filter { !desired.contains($0) }.map { prefix + $0 }
        center.removePendingNotificationRequests(withIdentifiers: obsolete + ["background-refresh-reminder5"])
        let deadline = date.formatted(date: .abbreviated, time: .shortened)
        for reminder in reminders {
            guard scheduleGeneration == ticket else { return }
            let interval = reminder.date.timeIntervalSinceNow
            guard interval > 0 else { continue }
            let content = UNMutableNotificationContent()
            content.title = reminder.atExpiration ? "Omega Store may have expired" : "Renew Omega Store"
            content.body = reminder.atExpiration
                ? "If Omega Store won’t open, reinstall it with Omega Loader on your Mac using the same team."
                : "Your signature expires \(deadline). Connect your local VPN to renew."
            content.sound = .default
            content.categoryIdentifier = Self.category
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            do {
                try await center.add(UNNotificationRequest(identifier: prefix + reminder.key, content: content, trigger: trigger))
            } catch {
                alertFailure = "Couldn’t schedule every alert. Check notification access and try again."
            }
        }
    }

    private func record(_ message: String) {
        status = message
        UserDefaults.standard.set(message, forKey: Self.statusKey)
    }

    /// Only the .refresh pipeline runs here. A binary update always needs
    /// its own review and explicit approval, even when automatic renewal is on.
    func renew(manual: Bool) async -> UIBackgroundFetchResult {
        let prefs = UserDefaults.standard
        guard manual || prefs.isBackgroundRefreshEnabled else { return .noData }
        guard !running, !AppManager.shared.isActivelyManagingAnyApp else {
            if manual { record(OmegaRenewPolicy.Failure.busy.localizedDescription) }
            return .noData
        }
        running = true
        defer { running = false }
        await load()
        guard DatabaseManager.shared.isStarted else {
            if manual { record("Omega Store is starting. Try again in a moment.") }
            return .failed
        }
        let db = DatabaseManager.shared.viewContext
        guard let store = InstalledApp.fetchAltStore(in: db) else {
            record("Couldn’t find the installed Store. Reopen Omega Store and try again.")
            return .failed
        }
        let now = Date()
        let includeApps = !manual && prefs.bool(forKey: Self.includeAppsKey)
        let candidates = includeApps ? InstalledApp.fetchAppsForRefreshingAll(in: db) : [store]
        var attempts = prefs.dictionary(forKey: Self.attemptsKey) as? [String: Date] ?? [:]
        let targets = candidates.filter {
            OmegaRenewPolicy.shouldRefresh($0.bundleIdentifier, expiry: deadline($0), now: now, attempts: attempts,
                                           manual: manual, automated: prefs.isBackgroundRefreshEnabled, includeApps: includeApps)
        }
        // load() awaited notification settings. Another installation or refresh
        // could have started since we last checked.
        guard !targets.isEmpty, !AppManager.shared.isActivelyManagingAnyApp else { return .noData }
        guard AuthManager.shared.isAuthenticated, PairingFileManager.shared.hasPairingFile() else {
            record("Complete device pairing and sign in before renewing.")
            return .failed
        }
        lastAttempt = now
        prefs.set(now, forKey: Self.lastAttemptKey)
        attempts = attempts.filter { now.timeIntervalSince($0.value) >= 0 && now.timeIntervalSince($0.value) < 3 * 3600 }
        for target in targets { attempts[target.bundleIdentifier] = now }
        prefs.set(attempts, forKey: Self.attemptsKey)
        let original = targets.map { ($0.bundleIdentifier, deadline($0)) }
        let group = RefreshGroup(dbContext: DatabaseManager.shared.persistentContainer.newBackgroundContext())
        let results: [String: Result<InstalledApp, Error>] = await withCheckedContinuation { continuation in
            group.completionHandler = { results in continuation.resume(returning: results) }
            AppManager.shared.refresh(targets, presentingViewController: nil, group: group)
        }
        var advanced = 0
        var failed = false
        for (id, previous) in original {
            guard case .success(let item)? = results[id], let context = item.managedObjectContext else {
                failed = true
                continue
            }
            let objectID = item.objectID
            let renewed = context.performAndWait { () -> Date? in
                guard let record = try? context.existingObject(with: objectID) as? InstalledApp else { return nil }
                return OmegaRenewPolicy.deadline(record.expirationDate, extensions: record.appExtensions.map(\.expirationDate))
            }
            guard let updated = renewed else {
                failed = true
                continue
            }
            if updated > previous { advanced += 1 }
            if id == StoreApp.altstoreAppID { await schedule(for: updated) }
        }
        if failed {
            record("Renewal incomplete. Check the VPN, signing team and My Apps for details.")
            return .failed
        }
        if advanced == 0 {
            record("The expiration date didn’t advance. Try again later.")
            return .noData
        }
        let onlyStore = original.count == 1 && original.first?.0 == StoreApp.altstoreAppID
        record(onlyStore ? "Omega Store renewed." : "Renewed \(advanced) of \(targets.count) apps due soon.")
        return .newData
    }
}
