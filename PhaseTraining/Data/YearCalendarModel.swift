// YearCalendarModel.swift: the twelve months from the start of this month,
// laid out for the Progress "Your year" card. Pure date math over the
// primary sport's season months and the planner's deload projection. No
// stores; every call uses the Calendar the model was built with.
//
// The calendar shows season dates. The planner applies a phase flip at the
// next training-week start, so the two can differ for up to six days; the
// dates are not snapped.

import Foundation

struct YearCalendarModel {

    /// One run of days in a single phase. `end` is exclusive and clipped to
    /// the window.
    struct Block: Equatable {
        let phase: SeasonPhase
        let focus: TrainingGoal
        let start: Date
        let end: Date
        /// Contains today.
        let isCurrent: Bool
        /// The phase carries on past the window, so `end` is the window edge
        /// and not a real date.
        let endsAfterWindow: Bool
        /// Planned deload weeks whose Monday falls in this block.
        let deloadWeeks: Int
    }

    let calendar: Calendar
    let today: Date
    let windowStart: Date
    /// Exclusive.
    let windowEnd: Date
    let monthStarts: [Date]
    let blocks: [Block]
    /// False when there is no primary sport or it has no season months.
    let hasSeasonMonths: Bool
    /// Starts of the deload weeks that overlap the window.
    let deloadWeekStarts: [Date]

    /// `arc[i]` is the training week `i * 7` days after
    /// `today.startOfTrainingWeek(calendar:)`.
    init(memory: TrainingMemory, arc: [ArcWeek], today: Date, calendar: Calendar = .current) {
        self.calendar = calendar
        let day = calendar.startOfDay(for: today)
        self.today = day

        let monthComps = calendar.dateComponents([.year, .month], from: day)
        let start = calendar.date(from: monthComps) ?? day
        let end = calendar.date(byAdding: .month, value: 12, to: start) ?? start
        self.windowStart = start
        self.windowEnd = end
        self.monthStarts = (0..<12).compactMap { calendar.date(byAdding: .month, value: $0, to: start) }

        let months = memory.primarySport.flatMap { memory.seasonMonthsBySport[$0] }
        self.hasSeasonMonths = months != nil

        // Deload marks: weeks flagged in the arc that overlap the window.
        let thisWeek = today.startOfTrainingWeek(calendar: calendar)
        var marks: [Date] = []
        for (i, week) in arc.enumerated() where week.deloadWeek {
            guard let weekStart = calendar.date(byAdding: .day, value: i * 7, to: thisWeek),
                  let weekEnd = calendar.date(byAdding: .day, value: 7, to: weekStart),
                  weekEnd > start, weekStart < end else { continue }
            marks.append(weekStart)
        }
        self.deloadWeekStarts = marks

        // Phase runs.
        struct Run { let phase: SeasonPhase; let start: Date; let end: Date; let endsAfterWindow: Bool }
        let runs: [Run]
        if let months {
            let timeline = SeasonTimeline.blocks(from: start, months: months, peakDate: memory.peakDate,
                                                 count: 12, calendar: calendar)
            let afterWindow = SeasonTimeline.phase(on: end, months: months, peakDate: memory.peakDate,
                                                   calendar: calendar)
            runs = timeline.enumerated().map { i, b in
                Run(phase: b.phase, start: b.start, end: b.end,
                    endsAfterWindow: i == timeline.count - 1 && b.phase == afterWindow)
            }
        } else {
            runs = [Run(phase: memory.seasonForPlanner(weekOf: today, calendar: calendar),
                        start: start, end: end, endsAfterWindow: true)]
        }

        // A deload week belongs to the block holding its Monday, the first
        // block when the Monday is before the window.
        var deloads = Array(repeating: 0, count: runs.count)
        for mark in marks {
            let index = mark < start
                ? 0
                : (runs.firstIndex { $0.start <= mark && mark < $0.end } ?? runs.count - 1)
            deloads[index] += 1
        }

        self.blocks = runs.enumerated().map { i, r in
            Block(phase: r.phase, focus: memory.focus(for: r.phase), start: r.start, end: r.end,
                  isCurrent: r.start <= day && day < r.end,
                  endsAfterWindow: r.endsAfterWindow, deloadWeeks: deloads[i])
        }
    }

    // MARK: - Position

    /// 0...1 across the window, counted in calendar days so a DST change does
    /// not shift it.
    func fraction(of date: Date) -> Double {
        let total = days(from: windowStart, to: windowEnd)
        guard total > 0 else { return 0 }
        let offset = days(from: windowStart, to: calendar.startOfDay(for: date))
        return min(max(Double(offset) / Double(total), 0), 1)
    }

    var todayFraction: Double { fraction(of: today) }

    private func days(from a: Date, to b: Date) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: a), to: calendar.startOfDay(for: b)).day ?? 0
    }

    // MARK: - Copy

    /// "Now until Mar 31 · 15 weeks left", "Apr 1 to Oct 5 · 27 weeks",
    /// "From Dec 1", "Now, no end date" or "Now, past Nov 2027".
    func dateLine(for block: Block) -> String {
        if block.endsAfterWindow {
            if block.isCurrent {
                guard hasSeasonMonths,
                      let lastDay = calendar.date(byAdding: .day, value: -1, to: windowEnd) else {
                    return "Now, no end date"
                }
                return "Now, past \(format(lastDay, template: "MMMyyyy"))"
            }
            return "From \(format(block.start, template: "MMMd"))"
        }
        let lastDay = calendar.date(byAdding: .day, value: -1, to: block.end) ?? block.end
        let last = format(lastDay, template: "MMMd")
        if block.isCurrent {
            let weeks = Self.weeks(days(from: today, to: block.end))
            return "Now until \(last) · \(weeks) \(weeks == 1 ? "week" : "weeks") left"
        }
        let weeks = Self.weeks(days(from: block.start, to: block.end))
        return "\(format(block.start, template: "MMMd")) to \(last) · \(weeks) \(weeks == 1 ? "week" : "weeks")"
    }

    /// "In-season, Strength focus, Now until Mar 31, 15 weeks left, 4 deload weeks".
    func accessibilityLabel(for block: Block) -> String {
        var label = "\(block.phase.label), \(block.focus.label) focus, "
            + dateLine(for: block).replacingOccurrences(of: " · ", with: ", ")
        if block.deloadWeeks > 0 {
            label += ", \(block.deloadWeeks) deload \(block.deloadWeeks == 1 ? "week" : "weeks")"
        }
        return label
    }

    private static func weeks(_ days: Int) -> Int {
        max(1, Int((Double(days) / 7).rounded()))
    }

    private func format(_ date: Date, template: String) -> String {
        let f = DateFormatter()
        f.locale = calendar.locale ?? .current
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.setLocalizedDateFormatFromTemplate(template)
        return f.string(from: date)
    }
}
