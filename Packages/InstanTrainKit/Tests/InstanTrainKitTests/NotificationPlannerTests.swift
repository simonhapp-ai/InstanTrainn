import XCTest
@testable import InstanTrainKit

final class NotificationPlannerTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    /// Monday 7 Dec 2026, 07:00.
    private var monday: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 7))! }

    private func input(now: Date? = nil, today: DailyStreak.Day = .init(planned: true, trainedFully: false, trainedAny: false, feeling: nil),
                       streak: Int = 5, article: (String, String)? = ("rir", "RIR erklärt")) -> NotificationPlanner.Input {
        let calendar = self.calendar
        return .init(now: now ?? monday, plannedTitle: { day in
            [2, 4, 6].contains(calendar.component(.weekday, from: day)) ? "Ganzkörper" : nil // Mo, Mi, Fr
        }, today: today, streak: Streak(count: streak, isCurrentDone: false), workoutsThisWeek: 2,
           unreadArticle: article.map { (slug: $0.0, title: $0.1) })
    }

    func testAWeekHasCheckInsTrainingDaysSundayAndOneArticle() {
        let plan = NotificationPlanner.plan(input(), settings: NotificationSettings(), calendar: calendar)
        XCTAssertEqual(plan.filter { $0.kind == .checkIn }.count, 7)
        XCTAssertEqual(plan.filter { $0.kind == .training }.count, 3)
        XCTAssertEqual(plan.filter { $0.kind == .progress }.count, 1)
        XCTAssertEqual(plan.filter { $0.kind == .article }.map(\.target), ["rir"])
        XCTAssertTrue(plan.first { $0.kind == .training }!.body.contains("Deine Serie: 5 Tage"))
        // Never more than two on one day apart from Sunday/Wednesday extras, nothing at night.
        for item in plan { XCTAssertTrue((8...20).contains(calendar.component(.hour, from: item.date))) }
    }

    func testDoneThingsAreNotReminded() {
        let done = DailyStreak.Day(planned: true, trainedFully: true, trainedAny: true, feeling: .normal)
        let plan = NotificationPlanner.plan(input(today: done), settings: NotificationSettings(), calendar: calendar)
        let todayKey = DailyCheckIn.dayKey(monday, calendar: calendar)
        XCTAssertFalse(plan.contains { $0.id.hasSuffix(todayKey) && [.checkIn, .training].contains($0.kind) })
    }

    func testTheStreakReminderOnlyOnAnOpenFreeDay() {
        let tuesday = calendar.date(byAdding: .day, value: 1, to: monday)!
        let open = DailyStreak.Day(planned: false, trainedFully: false, trainedAny: false, feeling: nil)
        let plan = NotificationPlanner.plan(input(now: tuesday, today: open), settings: NotificationSettings(), calendar: calendar)
        XCTAssertEqual(plan.filter { $0.kind == .streak }.count, 1)
        XCTAssertEqual(NotificationPlanner.plan(input(now: tuesday, today: open, streak: 1), settings: NotificationSettings(),
                                                calendar: calendar).filter { $0.kind == .streak }.count, 0, "no streak to lose")
    }

    func testSwitchedOffKindsAndPastTimesAreSkipped() {
        let settings = NotificationSettings(enabled: [.training])
        let evening = calendar.date(bySettingHour: 21, minute: 0, second: 0, of: monday)!
        let plan = NotificationPlanner.plan(input(now: evening), settings: settings, calendar: calendar)
        XCTAssertEqual(Set(plan.map(\.kind)), [.training])
        XCTAssertTrue(plan.allSatisfy { $0.date > evening })
    }

    func testTheArticleFitsTheGoal() {
        let articles = ArticleLibrary.bundled
        let pick = NotificationPlanner.unreadArticle(articles, read: [], goal: .strength)
        XCTAssertTrue(pick?.tags.contains { ["kraft", "1rm", "progression"].contains($0) } == true)
        XCTAssertNil(NotificationPlanner.unreadArticle(articles, read: Set(articles.map(\.slug)), goal: .muscle))
    }
}
