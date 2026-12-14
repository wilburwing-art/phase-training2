// MesocycleProgression.swift — this week's place in the training arc, for
// the SeasonPhaseBadge and the season engine.
//
// Build 103 added the badge warning; program quality 1.4 made the planner's
// arc (`PlanArc`, stored as `WeekOverrides.arcDeload`) the only deload clock.
// The caller hands in an `ArcPosition` (`PlanStore.arcPosition`): a build
// week with its place in the build streak, or the deload week. Event prep is
// governed by the peak date (taper window) before the arc is read.
//
// Pure value math. No I/O, no DB.

import Foundation

enum MesocycleProgression {

    /// Where this week sits in the planner's arc.
    enum ArcPosition: Equatable {
        /// `week` is 1-indexed in the build streak. `deloadNext` is true when
        /// the arc projects next week as the deload.
        case build(week: Int, deloadNext: Bool)
        case deload
    }

    enum DeloadState: Equatable {
        case build              // normal training week
        case deloadNextWeek     // deload one week away — surface the warning
        case deload             // this IS the deload week
        case taper              // event-prep taper (T-7 to T-0)
        case peak               // event-prep peak (day 0)
        case offCycle           // no arc known
    }

    struct Status: Equatable {
        let state: DeloadState
        /// 1-indexed week in the build streak. nil outside build weeks.
        let weekOfCycle: Int?
        /// Short pill label: "DELOAD", "BUILD W3", etc. Empty when offCycle.
        let badge: String
        /// One-liner the badge meta line can use.
        let detail: String
    }

    /// Status from the arc position + the phase + (optional) days-to-peak.
    /// nil arc → offCycle.
    static func status(
        phase: SeasonPhase,
        arc: ArcPosition?,
        daysUntilPeak: Int?
    ) -> Status {
        // Event-prep: peak date wins. We only fall back to the arc when
        // there's no peak set — defensive, since the SeasonsEditorSheet
        // requires a peak for .eventPrep but legacy saves might be missing.
        if phase == .eventPrep, let days = daysUntilPeak {
            if days <= 0 {
                return Status(
                    state: .peak,
                    weekOfCycle: nil,
                    badge: "PEAK",
                    detail: days == 0 ? "Today is the peak." : "Peak passed \(-days)d ago."
                )
            }
            if days <= 7 {
                return Status(
                    state: .taper,
                    weekOfCycle: nil,
                    badge: "TAPER",
                    detail: "T-\(days)d taper. Volume drops, intensity holds."
                )
            }
            if days <= 14 {
                return Status(
                    state: .deloadNextWeek,
                    weekOfCycle: nil,
                    badge: "TAPER NEXT",
                    detail: "T-\(days)d. Taper starts in one week."
                )
            }
            // Far from peak — fall through to the arc below.
        }

        switch arc {
        case nil:
            return Status(state: .offCycle, weekOfCycle: nil, badge: "", detail: phase.subtitle)
        case .deload:
            return Status(
                state: .deload,
                weekOfCycle: nil,
                badge: "DELOAD WK",
                detail: "Deload. Volume −30%, intensity holds. Earn the recovery."
            )
        case .build(let week, true):
            return Status(
                state: .deloadNextWeek,
                weekOfCycle: week,
                badge: "DELOAD NEXT",
                detail: "Week \(week) of the build. Deload starts in one week, so push the top sets."
            )
        case .build(let week, false):
            return Status(
                state: .build,
                weekOfCycle: week,
                badge: "BUILD W\(week)",
                detail: "Week \(week) of the build. \(phase.subtitle)"
            )
        }
    }
}
