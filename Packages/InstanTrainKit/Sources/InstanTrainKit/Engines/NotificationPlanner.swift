import Foundation

/// Local notifications for the next days – deterministic, rebuilt whenever the data changes, so a
/// reminder for something already done is removed before it fires. At most two a day (morning +
/// evening), nothing at night, no marketing.
public enum NotificationKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case checkIn = "check_in"
    case training
    case streak
    case progress
    case article

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .checkIn: "Wie geht es dir heute?"
        case .training: "Heute steht Training an"
        case .streak: "Serie in Gefahr"
        case .progress: "Dein Wochenfortschritt"
        case .article: "Neue Beiträge"
        }
    }

    public var detail: String {
        switch self {
        case .checkIn: "Morgens, wenn du noch nicht eingecheckt hast"
        case .training: "An deinen Trainingstagen"
        case .streak: "Abends, nur wenn deine Serie heute noch offen ist"
        case .progress: "Sonntagabend: deine Woche auf einen Blick"
        case .article: "Höchstens einer pro Woche, passend zu deinem Ziel"
        }
    }

    /// Where a tap leads (`instantrain://…`).
    public var route: String {
        switch self {
        case .checkIn: "checkin"
        case .training, .streak: "today"
        case .progress: "progress"
        case .article: "article"
        }
    }
}

public struct PlannedNotification: Hashable, Sendable {
    public var id: String
    public var kind: NotificationKind
    public var title: String
    public var body: String
    public var date: Date
    /// Extra routing info (the article slug).
    public var target: String?
}

public struct NotificationSettings: Hashable, Sendable, Codable {
    public var enabled: Set<NotificationKind>
    /// Morning slot (check-in) and evening slot (training/streak), hours.
    public var morningHour: Int
    public var trainingHour: Int

    public init(enabled: Set<NotificationKind> = Set(NotificationKind.allCases), morningHour: Int = 8, trainingHour: Int = 17) {
        self.enabled = enabled
        self.morningHour = morningHour
        self.trainingHour = trainingHour
    }
}

public enum NotificationPlanner {
    public struct Input: Sendable {
        public var now: Date
        /// Planned workout title per day (nil = free day), from `plan.day(on:)`.
        public var plannedTitle: @Sendable (Date) -> String?
        /// How a day stands for the streak (only today is known; future days are open).
        public var today: DailyStreak.Day
        public var streak: Streak
        /// Workouts finished this week (for the Sunday text).
        public var workoutsThisWeek: Int
        /// The next unread article for the user's goal.
        public var unreadArticle: (slug: String, title: String)?

        public init(now: Date, plannedTitle: @escaping @Sendable (Date) -> String?, today: DailyStreak.Day, streak: Streak,
                    workoutsThisWeek: Int, unreadArticle: (slug: String, title: String)?) {
            self.now = now
            self.plannedTitle = plannedTitle
            self.today = today
            self.streak = streak
            self.workoutsThisWeek = workoutsThisWeek
            self.unreadArticle = unreadArticle
        }
    }

    public static let days = 7
    static let streakHour = 20
    static let articleHour = 12
    static let progressHour = 18

    public static func plan(_ input: Input, settings: NotificationSettings, calendar: Calendar = .current) -> [PlannedNotification] {
        var result: [PlannedNotification] = []
        let todayStart = calendar.startOfDay(for: input.now)
        func at(_ day: Date, _ hour: Int, _ minute: Int = 0) -> Date? {
            calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day)
        }
        func add(_ kind: NotificationKind, _ day: Date, hour: Int, minute: Int = 0, title: String, body: String, target: String? = nil) {
            guard settings.enabled.contains(kind), let date = at(day, hour, minute), date > input.now else { return }
            let key = DailyCheckIn.dayKey(day, calendar: calendar)
            result.append(PlannedNotification(id: "\(kind.rawValue)-\(key)", kind: kind, title: title, body: body, date: date, target: target))
        }

        for offset in 0..<days {
            guard let day = calendar.date(byAdding: .day, value: offset, to: todayStart) else { continue }
            let isToday = offset == 0
            let planned = input.plannedTitle(day)

            // Morning: the check-in (not if already done today).
            if !(isToday && input.today.feeling != nil) {
                add(.checkIn, day, hour: settings.morningHour, title: "Wie geht es dir heute?",
                    body: "Ein Tipp genügt – so passt die App dein Training an deinen Tag an.")
            }

            // Evening: training on plan days, otherwise the streak – never both.
            if let planned {
                let done = isToday && (input.today.trainedFully || input.today.feeling == .sick)
                if !done {
                    let streakText = input.streak.count >= 2 && isToday ? " Deine Serie: \(input.streak.count) Tage." : ""
                    add(.training, day, hour: settings.trainingHour, title: "Heute steht Training an",
                        body: "\(planned) wartet – deine Gewichte sind schon vorbereitet.\(streakText)")
                }
            } else if isToday, input.streak.count >= 2, !input.today.counts {
                add(.streak, day, hour: streakHour, title: "Deine Serie: \(input.streak.count) Tage 🔥",
                    body: "Ein kurzer Check-in hält sie am Leben.")
            }

            // Sunday evening: the week.
            if calendar.component(.weekday, from: day) == 1 {
                let count = isToday ? input.workoutsThisWeek : nil
                let body = count.map { $0 == 0 ? "Neue Woche, neue Chance – schau, wo du stehst." : "\($0) Training\($0 == 1 ? "" : "s") diese Woche – sieh dir an, was sich getan hat." }
                    ?? "Deine Woche ist rum – sieh dir an, was sich getan hat."
                add(.progress, day, hour: progressHour, title: "Sieh dir deinen Fortschritt an", body: body)
            }

            // Wednesday noon: one unread article.
            if calendar.component(.weekday, from: day) == 4, let article = input.unreadArticle {
                add(.article, day, hour: articleHour, minute: 30, title: "Neu für dich", body: article.title, target: article.slug)
            }
        }
        return result.sorted { $0.date < $1.date }
    }

    /// Which unread article fits the goal best (goal tags first, then newest = last in the list).
    public static func unreadArticle(_ articles: [Article], read: Set<String>, goal: OnboardingGoal?) -> Article? {
        let unread = articles.filter { !read.contains($0.slug) }
        let tags: Set<String> = switch goal {
        case .muscle: ["hypertrophie", "volumen"]
        case .strength: ["kraft", "1rm", "progression"]
        case .fitness: ["ausdauer", "regeneration", "grundlagen"]
        case nil: ["grundlagen"]
        }
        return unread.last { !tags.isDisjoint(with: $0.tags) } ?? unread.last
    }
}
