import Foundation
import InstanTrainKit
#if canImport(HealthKit)
import HealthKit
#endif

/// One night of sleep (assigned to the morning it ended).
struct SleepNight: Hashable, Identifiable, Sendable {
    var id: Date { date }
    /// Start of the day the night ended.
    var date: Date
    var hoursAsleep: Double
}

struct DailySteps: Hashable, Identifiable, Sendable {
    var id: Date { date }
    var date: Date
    var steps: Double
}

/// Apple Health context. For now only **steps and sleep** are read (decision 2026-11-30);
/// more types come later. Read-only and on-device only: never uploaded, never used for
/// analytics or advertising.
@MainActor
protocol HealthDataService: AnyObject {
    var isAvailable: Bool { get }
    var hasRequestedAuthorization: Bool { get }
    func requestAuthorization() async throws
    func todaySteps() async -> Double?
    func dailySteps(days: Int) async -> [DailySteps]
    func sleep(nights: Int) async -> [SleepNight]
}

@MainActor
final class HealthKitService: HealthDataService {
    private static let requestedKey = "health.authorizationRequested.v2"
    private let defaults: UserDefaults
    #if canImport(HealthKit)
    private let store = HKHealthStore()
    #endif

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var isAvailable: Bool {
        #if canImport(HealthKit)
        HKHealthStore.isHealthDataAvailable()
        #else
        false
        #endif
    }

    var hasRequestedAuthorization: Bool { defaults.bool(forKey: Self.requestedKey) }

    func requestAuthorization() async throws {
        #if canImport(HealthKit)
        guard isAvailable else { return }
        let types: Set<HKObjectType> = [
            HKQuantityType(.stepCount),
            HKCategoryType(.sleepAnalysis),
        ]
        try await store.requestAuthorization(toShare: [], read: types)
        defaults.set(true, forKey: Self.requestedKey)
        #endif
    }

    func todaySteps() async -> Double? {
        await dailySteps(days: 1).last?.steps
    }

    func dailySteps(days: Int) async -> [DailySteps] {
        #if canImport(HealthKit)
        guard isAvailable, hasRequestedAuthorization, days > 0 else { return [] }
        let calendar = Calendar.current
        let end = Date.now
        guard let start = calendar.date(byAdding: .day, value: -(days - 1), to: calendar.startOfDay(for: end)) else { return [] }
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(.stepCount),
                                       predicate: HKQuery.predicateForSamples(withStart: start, end: end)),
            options: .cumulativeSum,
            anchorDate: start,
            intervalComponents: DateComponents(day: 1)
        )
        do {
            let collection = try await descriptor.result(for: store)
            var result: [DailySteps] = []
            collection.enumerateStatistics(from: start, to: end) { statistics, _ in
                result.append(DailySteps(date: statistics.startDate,
                                         steps: statistics.sumQuantity()?.doubleValue(for: .count()) ?? 0))
            }
            return result
        } catch {
            // No permission or no data – HealthKit doesn't tell us which, by design.
            return []
        }
        #else
        return []
        #endif
    }

    func sleep(nights: Int) async -> [SleepNight] {
        #if canImport(HealthKit)
        guard isAvailable, hasRequestedAuthorization, nights > 0 else { return [] }
        let calendar = Calendar.current
        guard let start = calendar.date(byAdding: .day, value: -nights, to: calendar.startOfDay(for: .now))?
            .addingTimeInterval(-6 * 3600) else { return [] }
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis),
                                         predicate: HKQuery.predicateForSamples(withStart: start, end: .now))],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        do {
            let asleepValues: Set<Int> = [
                HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue,
                HKCategoryValueSleepAnalysis.asleepCore.rawValue,
                HKCategoryValueSleepAnalysis.asleepDeep.rawValue,
                HKCategoryValueSleepAnalysis.asleepREM.rawValue,
            ]
            let samples = try await descriptor.result(for: store).filter { asleepValues.contains($0.value) }
            let byMorning = Dictionary(grouping: samples) { calendar.startOfDay(for: $0.endDate) }
            return byMorning
                .map { day, samples in
                    SleepNight(date: day, hoursAsleep: samples.reduce(0) { $0 + $1.endDate.timeIntervalSince($1.startDate) } / 3600)
                }
                .sorted { $0.date < $1.date }
                .suffix(nights)
        } catch {
            AppLog.health.info("Sleep data not available")
            return []
        }
        #else
        return []
        #endif
    }
}

/// Previews / tests / devices without HealthKit.
@MainActor
final class MockHealthDataService: HealthDataService {
    var isAvailable: Bool = true
    var hasRequestedAuthorization: Bool = false
    var stepsPerDay: [Double] = [6_200, 8_900, 7_400, 11_200, 5_300, 9_800, 8_432]
    var sleepHours: [Double] = [7.2, 6.4, 7.8, 8.1, 6.9, 7.5, 7.0]

    func requestAuthorization() async throws { hasRequestedAuthorization = true }
    func todaySteps() async -> Double? { hasRequestedAuthorization ? stepsPerDay.last : nil }

    func dailySteps(days: Int) async -> [DailySteps] {
        guard hasRequestedAuthorization else { return [] }
        let today = Calendar.current.startOfDay(for: .now)
        return stepsPerDay.suffix(days).enumerated().map { index, steps in
            DailySteps(date: today.addingTimeInterval(TimeInterval((index - min(days, stepsPerDay.count) + 1) * 86_400)), steps: steps)
        }
    }

    func sleep(nights: Int) async -> [SleepNight] {
        guard hasRequestedAuthorization else { return [] }
        let today = Calendar.current.startOfDay(for: .now)
        return sleepHours.suffix(nights).enumerated().map { index, hours in
            SleepNight(date: today.addingTimeInterval(TimeInterval((index - min(nights, sleepHours.count) + 1) * 86_400)), hoursAsleep: hours)
        }
    }
}
