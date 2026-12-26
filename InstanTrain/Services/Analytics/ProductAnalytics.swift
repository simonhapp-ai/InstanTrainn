import Foundation

/// Product events. No third-party analytics in the MVP.
/// Properties must never contain HealthKit values, body data, food data or personal data.
enum AnalyticsEvent: String, CaseIterable, Sendable {
    case appOpened = "app_opened"
    case workoutStarted = "workout_started"
    case exerciseSelected = "exercise_selected"
    case setCompleted = "set_completed"
    case exerciseSwitched = "exercise_switched"
    case conversionUsed = "conversion_used"
    case conversionAdjusted = "conversion_adjusted"
    case workoutCompleted = "workout_completed"
    case personalRecord = "personal_record"
    case liveActivityStarted = "live_activity_started"
    case liveActivityAction = "live_activity_action"
    case foodAdded = "food_added"
    case barcodeScanned = "barcode_scanned"
    case barcodeFound = "barcode_found"
    case barcodeMissing = "barcode_missing"
    case geminiRequest = "gemini_request"
    case geminiSuccess = "gemini_success"
    case geminiFailure = "gemini_failure"
    case healthkitConnected = "healthkit_connected"
    case planAdapted = "plan_adapted"
}

@MainActor
protocol ProductAnalytics: AnyObject {
    func track(_ event: AnalyticsEvent, _ properties: [String: String])
}

extension ProductAnalytics {
    func track(_ event: AnalyticsEvent) { track(event, [:]) }
}

/// DEBUG-only local analytics: events go to the unified log, nowhere else.
@MainActor
final class LocalProductAnalytics: ProductAnalytics {
    /// Keys that are allowed in properties. Anything else is dropped.
    static let allowedPropertyKeys: Set<String> = [
        "focus", "exercise", "source", "origin", "action", "task", "reason", "count", "mode", "kind",
    ]

    private(set) var recordedEvents: [(AnalyticsEvent, [String: String])] = []

    func track(_ event: AnalyticsEvent, _ properties: [String: String]) {
        let safe = properties.filter { Self.allowedPropertyKeys.contains($0.key) }
        #if DEBUG
        recordedEvents.append((event, safe))
        if recordedEvents.count > 200 { recordedEvents.removeFirst(recordedEvents.count - 200) }
        let description = safe.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " ")
        AppLog.analytics.debug("\(event.rawValue, privacy: .public) \(description, privacy: .private)")
        #endif
    }
}
