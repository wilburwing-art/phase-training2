// SeasonTimeline.swift: the year calendar behind a sport's season phase.
// Pure date math over the months a sport is in season plus an optional peak
// date. No stores; every call takes the Calendar to use.

import Foundation

/// The months a sport is in season, 1 to 12, inclusive at both ends.
/// `endMonth < startMonth` wraps the year: Dec to Mar is (12, 3).
struct SeasonMonths: Codable, Hashable {
    var startMonth: Int
    var endMonth: Int

    /// "Dec to Mar", or "Jul" when the range is one month. Months outside
    /// 1 to 12 clamp the way the timeline reads them.
    func label(calendar: Calendar = .current) -> String {
        let symbols = calendar.shortStandaloneMonthSymbols
        let start = SeasonTimeline.clampedMonth(startMonth)
        let end = SeasonTimeline.clampedMonth(endMonth)
        guard symbols.count == 12 else { return "" }
        if start == end { return symbols[start - 1] }
        return "\(symbols[start - 1]) to \(symbols[end - 1])"
    }
}

enum SeasonTimeline {
    /// Weeks before the season start (and before a peak date) that count as
    /// the lead-in: pre-season, or event prep when a peak date is set.
    static let preSeasonWeeks = 8

    /// One run of days in a single phase. `end` is exclusive; both ends are
    /// the start of a day.
    struct PhaseBlock: Equatable {
        let phase: SeasonPhase
        let start: Date
        let end: Date
    }

    /// The phase on `date`. A peak date wins inside its lead-in window
    /// (`preSeasonWeeks` before it, through the day itself). Otherwise
    /// in-season when the date's month lies in `months`, pre-season within
    /// `preSeasonWeeks` of the next season start, off-season otherwise.
    static func phase(on date: Date, months: SeasonMonths, peakDate: Date?, calendar: Calendar) -> SeasonPhase {
        let day = calendar.startOfDay(for: date)
        let leadInDays = preSeasonWeeks * 7

        if let peakDate {
            let peakDay = calendar.startOfDay(for: peakDate)
            if let windowStart = calendar.date(byAdding: .day, value: -leadInDays, to: peakDay),
               day >= windowStart, day <= peakDay {
                return .eventPrep
            }
        }

        let start = clampedMonth(months.startMonth)
        let end = clampedMonth(months.endMonth)
        let month = calendar.component(.month, from: day)
        let inSeason = start <= end
            ? (month >= start && month <= end)
            : (month >= start || month <= end)
        if inSeason { return .inSeason }

        if let nextStart = nextSeasonStart(after: day, startMonth: start, calendar: calendar),
           let days = calendar.dateComponents([.day], from: day, to: nextStart).day,
           days <= leadInDays {
            return .preSeason
        }
        return .offSeason
    }

    /// Phase blocks covering `count` calendar months from the start of
    /// `start`'s day. Consecutive equal phases are merged; a block boundary
    /// falls on the first day of the new phase.
    static func blocks(from start: Date, months: SeasonMonths, peakDate: Date?, count: Int = 12, calendar: Calendar) -> [PhaseBlock] {
        let first = calendar.startOfDay(for: start)
        guard count > 0,
              let limit = calendar.date(byAdding: .month, value: count, to: first) else { return [] }

        var blocks: [PhaseBlock] = []
        var runPhase = phase(on: first, months: months, peakDate: peakDate, calendar: calendar)
        var runStart = first
        var day = first
        while let next = calendar.date(byAdding: .day, value: 1, to: day), next < limit {
            day = next
            let p = phase(on: day, months: months, peakDate: peakDate, calendar: calendar)
            if p != runPhase {
                blocks.append(PhaseBlock(phase: runPhase, start: runStart, end: day))
                runPhase = p
                runStart = day
            }
        }
        blocks.append(PhaseBlock(phase: runPhase, start: runStart, end: limit))
        return blocks
    }

    /// The first day of `startMonth` strictly after `day`.
    private static func nextSeasonStart(after day: Date, startMonth: Int, calendar: Calendar) -> Date? {
        let year = calendar.component(.year, from: day)
        guard let thisYear = calendar.date(from: DateComponents(year: year, month: startMonth, day: 1)) else {
            return nil
        }
        if thisYear > day { return thisYear }
        return calendar.date(from: DateComponents(year: year + 1, month: startMonth, day: 1))
    }

    static func clampedMonth(_ m: Int) -> Int { min(max(m, 1), 12) }
}
