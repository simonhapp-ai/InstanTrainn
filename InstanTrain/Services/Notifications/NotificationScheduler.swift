import Foundation
import UserNotifications
import InstanTrainKit

/// Local notifications from `NotificationPlanner` (Kit): rebuilt after data changes (debounced) and on
/// every app start, so a reminder for something already done disappears before it fires. Opt-in,
/// local only – no push server, no marketing, no health values in the text.
@MainActor
final class NotificationScheduler {
    static let settingsKey = "notifications.settings"
    static let readArticlesKey = "notifications.readArticles"
    /// The single reminder of earlier versions – removed on the first reschedule.
    private static let legacyIds = ["workout-reminder"]

    private let center = UNUserNotificationCenter.current()
    private let defaults: UserDefaults
    private var pending: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// nil = switched off (or never switched on).
    var settings: NotificationSettings? {
        get { defaults.data(forKey: Self.settingsKey).flatMap { try? JSONDecoder().decode(NotificationSettings.self, from: $0) } }
        set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) { defaults.set(data, forKey: Self.settingsKey) }
            else { defaults.removeObject(forKey: Self.settingsKey) }
        }
    }

    var readArticles: Set<String> {
        get { Set(defaults.stringArray(forKey: Self.readArticlesKey) ?? []) }
        set { defaults.set(Array(newValue).sorted(), forKey: Self.readArticlesKey) }
    }

    func markRead(_ article: Article) { readArticles.insert(article.slug) }

    /// Asks iOS once; false when the user said no (the settings toggle stays off).
    func enable() async -> Bool {
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        if granted, settings == nil { settings = NotificationSettings() }
        return granted
    }

    func disableAll() {
        settings = nil
        Task { await removeOurs() }
    }

    /// Debounced: many writes in a row (a workout) schedule once.
    func scheduleSoon(_ build: @escaping @MainActor () -> NotificationPlanner.Input?) {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self, let input = build() else { return }
            await self.reschedule(input)
        }
    }

    func reschedule(_ input: NotificationPlanner.Input) async {
        await removeOurs()
        guard let settings, await center.notificationSettings().authorizationStatus == .authorized else { return }
        for item in NotificationPlanner.plan(input, settings: settings) {
            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = item.body
            content.sound = .default
            content.threadIdentifier = item.kind.rawValue
            content.userInfo = ["route": item.kind.route, "target": item.target ?? ""]
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: item.date)
            let request = UNNotificationRequest(identifier: item.id, content: content,
                                                trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
            try? await center.add(request)
        }
    }

    private func removeOurs() async {
        let prefixes = NotificationKind.allCases.map { $0.rawValue + "-" }
        let ids = await center.pendingNotificationRequests().map(\.identifier)
            .filter { id in prefixes.contains { id.hasPrefix($0) } || Self.legacyIds.contains(id) }
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }
}

/// Taps on a notification open the matching place (`instantrain://checkin`, `…/article?slug=`).
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let shared = NotificationRouter()
    @MainActor var open: ((URL) -> Void)?

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        guard let route = info["route"] as? String else { return }
        var components = URLComponents()
        components.scheme = SharedConfiguration.urlScheme
        components.host = route
        if let target = info["target"] as? String, !target.isEmpty { components.queryItems = [URLQueryItem(name: "slug", value: target)] }
        guard let url = components.url else { return }
        await MainActor.run { self.open?(url) }
    }

    /// Inside the app: still show it as a banner (rare – most reminders are for when the app is closed).
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions { [.banner, .sound] }
}
