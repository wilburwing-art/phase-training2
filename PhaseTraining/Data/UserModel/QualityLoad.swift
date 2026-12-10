// QualityLoad.swift — each day's training minutes split into the three
// qualities the user model tracks: strength, aerobic and tissue load
// (PLAN-user-model.md part 1, backlog 2026-12 user model 1.1).
//
// Same inputs, window and dedup rule as `GeneratorContext.buildLoadEvents`:
// in-app sessions, Health imports and sport logs over `FormModel.windowDays`,
// and a workout seen by two sources (logged in-app and recorded to Health)
// counts once. Here the dedup runs per quality: each source's minutes for a
// day are split by the weight table first, then each quality takes the
// largest source. A lift logged in-app plus its watch copy stays one lift;
// a lift in-app plus a run only Health saw keeps both, because they land on
// different qualities.

import Foundation

enum Quality: String, Codable, CaseIterable, Hashable, Sendable {
    case strength
    case aerobic
    case tissue
}

struct QualityLoadEvent: Equatable, Sendable {
    /// Start of the calendar day.
    let date: Date
    /// Weighted minutes per quality. A quality with no load that day is absent.
    let minutes: [Quality: Double]
}

enum QualityLoad {

    typealias Weights = [Quality: Double]

    /// An in-app lift session: all of it is strength work, and half of it
    /// loads tendons and joints.
    static let liftWeights: Weights = [.strength: 1.0, .tissue: 0.5]

    /// Sport classes for the per-sport table. Every catalog slug maps to one;
    /// an off-catalog slug falls to `.mixed`.
    enum SportClass: CaseIterable {
        /// Steady-state endurance: aerobic only.
        case endurance
        /// Climbing and skiing: high tissue load with an aerobic share.
        case tissueAndAerobic
        /// Barbell and gym sports: counted like an in-app lift.
        case strength
        /// Court, field, combat and board sports: intermittent aerobic work
        /// with impact and cutting.
        case mixed
        /// Mobility and skill practice: light on both.
        case light

        var weights: Weights {
            switch self {
            case .endurance:        return [.aerobic: 1.0]
            case .tissueAndAerobic: return [.tissue: 1.0, .aerobic: 0.5]
            case .strength:         return QualityLoad.liftWeights
            case .mixed:            return [.aerobic: 0.7, .tissue: 0.5]
            case .light:            return [.aerobic: 0.3, .tissue: 0.3]
            }
        }
    }

    /// Catalog slug to sport class. `QualityLoadTests` fails when a
    /// `Sport.catalog` slug is missing here.
    static let sportClasses: [String: SportClass] = [
        "running": .endurance,
        "trail-running": .endurance,
        "cycling": .endurance,
        "mountain-biking": .endurance,
        "swimming": .endurance,
        "rowing": .endurance,
        "paddle-sports": .endurance,
        "sup": .endurance,
        "hiking-trekking": .endurance,
        "thru-hiking": .endurance,

        "climbing": .tissueAndAerobic,
        "snow-sports": .tissueAndAerobic,
        "alpine-skiing": .tissueAndAerobic,
        "snowboarding": .tissueAndAerobic,
        "ski-mountaineering": .tissueAndAerobic,
        "mountaineering": .tissueAndAerobic,

        "powerlifting": .strength,
        "olympic-weightlifting": .strength,
        "bodybuilding": .strength,

        "crossfit": .mixed,
        "tennis": .mixed,
        "pickleball": .mixed,
        "soccer": .mixed,
        "basketball": .mixed,
        "volleyball": .mixed,
        "surfing": .mixed,
        "martial-arts": .mixed,
        "bjj": .mixed,
        "boxing": .mixed,
        "muay-thai": .mixed,
        "obstacle-course-racing": .mixed,

        "yoga": .light,
        "pilates": .light,
        "golf": .light,
        "general-fitness": .light,
    ]

    static func weights(for sport: Sport) -> Weights {
        (sportClasses[sport.slug] ?? .mixed).weights
    }

    /// A Health import carries only its coarse kind, so it maps to the
    /// class that kind most often is.
    static func weights(for kind: WorkoutKind) -> Weights {
        switch kind {
        case .strength: return liftWeights
        case .cardio:   return SportClass.endurance.weights
        case .sport:    return SportClass.mixed.weights
        }
    }

    /// One event per day with any load, oldest first, over the
    /// `FormModel.windowDays` days before `now`. Anything at or after `now`
    /// is skipped, as in `buildLoadEvents`.
    static func build(
        sessions: [SavedSession],
        importedWorkouts: [ImportedWorkout],
        sportLogs: [SportLogEntry],
        now: Date,
        calendar: Calendar = .current
    ) -> [QualityLoadEvent] {
        let today = calendar.startOfDay(for: now)
        guard let cutoff = calendar.date(byAdding: .day, value: -FormModel.windowDays, to: today) else {
            return []
        }
        typealias Item = (start: Date, seconds: TimeInterval, weights: Weights)
        func totals(_ items: [Item]) -> [Date: Weights] {
            var out: [Date: Weights] = [:]
            for item in items where item.start >= cutoff && item.start < now {
                let minutes = max(item.seconds, 0) / 60
                guard minutes > 0 else { continue }
                let day = calendar.startOfDay(for: item.start)
                for (quality, weight) in item.weights where weight > 0 {
                    out[day, default: [:]][quality, default: 0] += minutes * weight
                }
            }
            return out
        }
        let sources = [
            totals(sessions.map { ($0.startTime, TimeInterval($0.duration), liftWeights) }),
            totals(importedWorkouts.map { ($0.startTime, $0.duration, weights(for: $0.kind)) }),
            totals(sportLogs.map { ($0.date, TimeInterval($0.durationMinutes * 60), weights(for: $0.sport)) }),
        ]
        var byDay: [Date: Weights] = [:]
        for source in sources {
            for (day, minutes) in source {
                for (quality, value) in minutes {
                    byDay[day, default: [:]][quality] = max(byDay[day]?[quality] ?? 0, value)
                }
            }
        }
        return byDay
            .map { QualityLoadEvent(date: $0.key, minutes: $0.value) }
            .sorted { $0.date < $1.date }
    }
}
