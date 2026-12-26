import Foundation

public struct WeightPoint: Hashable, Sendable, Identifiable {
    public var id: Date { date }
    public var date: Date
    public var value: Double

    public init(date: Date, value: Double) {
        self.date = date
        self.value = value
    }
}

public struct BodyWeightSummary: Hashable, Sendable {
    public var current: Double
    public var sevenDayAverage: Double?
    /// Difference between the latest 7-day average and the one a week earlier.
    public var weeklyTrend: Double?
}

public enum RollingAverage {
    /// One value per calendar day (mean of that day's measurements), oldest first.
    public static func dailyValues(_ points: [WeightPoint], calendar: Calendar = .current) -> [WeightPoint] {
        let grouped = Dictionary(grouping: points) { calendar.startOfDay(for: $0.date) }
        return grouped
            .map { day, values in WeightPoint(date: day, value: values.map(\.value).reduce(0, +) / Double(values.count)) }
            .sorted { $0.date < $1.date }
    }

    /// Trailing average over `windowDays` calendar days for each day that has data.
    public static func calculateRollingAverage(
        _ points: [WeightPoint],
        windowDays: Int = 7,
        calendar: Calendar = .current
    ) -> [WeightPoint] {
        let daily = dailyValues(points, calendar: calendar)
        return daily.map { day in
            guard let windowStart = calendar.date(byAdding: .day, value: -(windowDays - 1), to: day.date) else {
                return day
            }
            let window = daily.filter { $0.date >= windowStart && $0.date <= day.date }
            return WeightPoint(date: day.date, value: window.map(\.value).reduce(0, +) / Double(window.count))
        }
    }

    public static func summary(_ points: [WeightPoint], calendar: Calendar = .current) -> BodyWeightSummary? {
        guard let latest = points.max(by: { $0.date < $1.date }) else { return nil }
        let averages = calculateRollingAverage(points, calendar: calendar)
        let currentAverage = averages.last
        var trend: Double?
        if let currentAverage,
           let weekAgo = calendar.date(byAdding: .day, value: -7, to: currentAverage.date),
           let previous = averages.last(where: { $0.date <= weekAgo }) {
            trend = currentAverage.value - previous.value
        }
        return BodyWeightSummary(current: latest.value, sevenDayAverage: currentAverage?.value, weeklyTrend: trend)
    }
}
