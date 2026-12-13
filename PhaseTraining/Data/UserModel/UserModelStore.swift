// UserModelStore.swift — the user model's persisted state (PLAN-user-model.md,
// backlog 2026-12 user model 1.3): fitted constants, corrections, frozen
// lift-trend predictions and test-week results.
//
// Four UserDefaults keys under the `pt_` prefix, so the erase sweep in
// `MemoryStore.wipeAllUserData` removes them. The store keeps no in-memory
// copy: every read decodes the key, so an erase leaves nothing behind to
// write back. All four ride in `BackupEnvelope` from schema 4.

import Foundation

// MARK: - Payloads

/// Fitted model constants. Only strength is fitted per user; aerobic and
/// tissue stay on `FormParams.prior`.
struct UserModelFit: Codable, Equatable, Sendable {
    var fittedAt: Date
    /// Nil until the strength fit has run.
    var strength: FormParams?
    /// True once the strength fit clears its data gate (8+ weeks at 2+
    /// sessions a week, 6+ main-lift e1RM points).
    var strengthIsLearned: Bool
    /// 10th to 90th percentile of the fitted fitness days. Nil on payloads
    /// written before user model 1.9.
    var strengthFitnessDaysRange: ClosedRange<Double>? = nil
    /// 10th to 90th percentile of the fitted fatigue days. Nil on payloads
    /// written before user model 1.9.
    var strengthFatigueDaysRange: ClosedRange<Double>? = nil
}

enum CorrectionReason: String, Codable, CaseIterable, Sendable {
    case illness, injury, travel, loggingError

    /// The reason as the belief page prints it.
    var label: String {
        switch self {
        case .illness:      return "Illness"
        case .injury:       return "Injury"
        case .travel:       return "Travel"
        case .loggingError: return "Logging error"
        }
    }
}

/// A date range the user excludes from every fit, with the reason they gave.
struct ModelCorrection: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
    var start: Date
    var end: Date
    var reason: CorrectionReason

    init(id: UUID = UUID(), start: Date, end: Date, reason: CorrectionReason) {
        self.id = id
        self.start = start
        self.end = end
        self.reason = reason
    }

    /// True when `date` falls on or between the start and end days.
    func covers(_ date: Date, calendar: Calendar = .current) -> Bool {
        let day = calendar.startOfDay(for: date)
        return day >= calendar.startOfDay(for: start) && day <= calendar.startOfDay(for: end)
    }
}

/// One lift-trend prediction frozen at the first foreground of each training
/// week, scored against the next logged e1RM for that lift.
struct FrozenLiftPrediction: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
    var lift: StrengthStandards.CanonicalLift
    var frozenAt: Date
    var mid: Double
    var low: Double
    var high: Double
    /// The last logged e1RM at freeze time, the baseline the trend must beat.
    var lastValue: Double
    /// The frozen line's slope in e1RM per day. Nil on payloads written
    /// before 1.6, read as 0.
    var slopePerDay: Double?
    /// The logged e1RM the prediction was scored against. Nil until scored.
    var actual: Double?
    /// Date of the logged set the prediction was scored against. Nil until scored.
    var scoredAt: Date?

    init(id: UUID = UUID(), lift: StrengthStandards.CanonicalLift, frozenAt: Date,
         mid: Double, low: Double, high: Double, lastValue: Double,
         slopePerDay: Double? = nil, actual: Double? = nil, scoredAt: Date? = nil) {
        self.id = id
        self.lift = lift
        self.frozenAt = frozenAt
        self.mid = mid
        self.low = low
        self.high = high
        self.lastValue = lastValue
        self.slopePerDay = slopePerDay
        self.actual = actual
        self.scoredAt = scoredAt
    }

    /// The frozen line read at `scoredAt`. Nil until scored.
    var trendValue: Double? {
        guard let scoredAt else { return nil }
        return mid + (slopePerDay ?? 0) * scoredAt.timeIntervalSince(frozenAt) / 86_400
    }
}

/// A top set from a test-week session (user model 3.4).
struct TestResult: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
    var lift: StrengthStandards.CanonicalLift
    /// The session's start time, the date `TwinInputs` gives each of its sets.
    var date: Date
    var weight: Double
    var reps: Int
    var e1RM: Double
    /// `SavedSession.id` of the test session. Nil on payloads written before 3.4.
    var sessionId: TimeInterval?
    /// The frozen trend line read at `date`. Nil when no prediction for the
    /// lift was frozen before the session, and on payloads written before 3.4.
    var predicted: Double?

    init(id: UUID = UUID(), lift: StrengthStandards.CanonicalLift, date: Date,
         weight: Double, reps: Int, e1RM: Double, sessionId: TimeInterval? = nil,
         predicted: Double? = nil) {
        self.id = id
        self.lift = lift
        self.date = date
        self.weight = weight
        self.reps = reps
        self.e1RM = e1RM
        self.sessionId = sessionId
        self.predicted = predicted
    }
}

// MARK: - Store

struct UserModelStore {
    static let fitKey = "pt_user_model_fit"
    static let correctionsKey = "pt_user_model_corrections"
    static let predictionsKey = "pt_lift_trend_predictions"
    static let testResultsKey = "pt_test_results"
    static let keys = [fitKey, correctionsKey, predictionsKey, testResultsKey]

    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var fit: UserModelFit? {
        get { read(Self.fitKey) }
        nonmutating set { write(newValue, Self.fitKey) }
    }

    var corrections: [ModelCorrection] {
        get { read(Self.correctionsKey) ?? [] }
        nonmutating set { write(newValue.isEmpty ? nil : newValue, Self.correctionsKey) }
    }

    var predictions: [FrozenLiftPrediction] {
        get { read(Self.predictionsKey) ?? [] }
        nonmutating set { write(newValue.isEmpty ? nil : newValue, Self.predictionsKey) }
    }

    var testResults: [TestResult] {
        get { read(Self.testResultsKey) ?? [] }
        nonmutating set { write(newValue.isEmpty ? nil : newValue, Self.testResultsKey) }
    }

    /// True when any correction covers `date`. Fits skip these days.
    func isExcluded(_ date: Date, calendar: Calendar = .current) -> Bool {
        corrections.contains { $0.covers(date, calendar: calendar) }
    }

    // MARK: - Coding

    private func read<T: Decodable>(_ key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return try? d.decode(T.self, from: data)
    }

    private func write<T: Encodable>(_ value: T?, _ key: String) {
        guard let value else {
            defaults.removeObject(forKey: key)
            return
        }
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        guard let data = PersistenceLog.attempt("UserModelStore encode", .data, { try e.encode(value) }) else { return }
        defaults.set(data, forKey: key)
    }
}
