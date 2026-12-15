// SeasonMonthsPicker.swift — optional season months for one sport, plus the
// row that replaces the manual phase chips once months are set.
//
// Unset must LOOK unset: the menus read "Start" and "End" and nothing is
// written until both are chosen. A lone start or end is held in @State.

import SwiftUI

struct SeasonMonthsPicker: View {
    let sport: Sport
    let months: SeasonMonths?
    let onChange: (SeasonMonths?) -> Void

    @State private var pendingStart: Int?
    @State private var pendingEnd: Int?

    private var calendar: Calendar { .current }

    private var start: Int? { months.map { SeasonTimeline.clampedMonth($0.startMonth) } ?? pendingStart }
    private var end: Int? { months.map { SeasonTimeline.clampedMonth($0.endMonth) } ?? pendingEnd }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Season months (optional)")
                .styled(.micro)
                .foregroundStyle(Color.ink3)
            HStack(spacing: 8) {
                monthMenu(kind: "start", title: "Start", value: start, set: setStart)
                Text("to")
                    .font(.scaled("Inter-Regular", size: 13))
                    .foregroundStyle(Color.ink2)
                monthMenu(kind: "end", title: "End", value: end, set: setEnd)
                if months != nil || pendingStart != nil || pendingEnd != nil {
                    Button("Clear") { clear() }
                        .styled(.micro)
                        .foregroundStyle(Color.ink3)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("season-months-clear-\(sport.slug)")
                }
            }
            if months == nil, pendingStart != nil, pendingEnd == nil {
                hint("Pick an end month")
            } else if months == nil, pendingEnd != nil, pendingStart == nil {
                hint("Pick a start month")
            }
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .styled(.body)
            .foregroundStyle(Color.ink3)
    }

    private func monthMenu(kind: String, title: String, value: Int?, set: @escaping (Int) -> Void) -> some View {
        let names = calendar.standaloneMonthSymbols
        let valueName = value.map { names[$0 - 1] }
        return Menu {
            Picker(title, selection: Binding(get: { value ?? 0 }, set: set)) {
                ForEach(1...12, id: \.self) { m in
                    Text(names[m - 1]).tag(m)
                }
            }
        } label: {
            Text(valueName ?? title)
                .font(.scaled("Inter-Regular", size: 13))
                .foregroundStyle(Color.ink)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(Color.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 999)
                        .stroke(Color.lineStrong, lineWidth: 0.5)
                )
                .clipShape(RoundedRectangle(cornerRadius: 999))
        }
        .accessibilityLabel("\(sport.name) season \(kind) month")
        .accessibilityValue(valueName ?? "Not set")
        .accessibilityIdentifier("season-months-\(kind)-\(sport.slug)")
    }

    private func setStart(_ m: Int) {
        if let months {
            onChange(SeasonMonths(startMonth: m, endMonth: months.endMonth))
        } else if let e = pendingEnd {
            commit(SeasonMonths(startMonth: m, endMonth: e))
        } else {
            pendingStart = m
        }
    }

    private func setEnd(_ m: Int) {
        if let months {
            onChange(SeasonMonths(startMonth: months.startMonth, endMonth: m))
        } else if let s = pendingStart {
            commit(SeasonMonths(startMonth: s, endMonth: m))
        } else {
            pendingEnd = m
        }
    }

    private func commit(_ value: SeasonMonths) {
        pendingStart = nil
        pendingEnd = nil
        onChange(value)
    }

    private func clear() {
        pendingStart = nil
        pendingEnd = nil
        onChange(nil)
    }
}

/// Shown instead of the manual phase chips for a sport with season months.
struct DerivedSeasonRow: View {
    let sport: Sport
    let phase: SeasonPhase
    let months: SeasonMonths

    var body: some View {
        let range = months.label()
        VStack(alignment: .leading, spacing: 6) {
            Text(phase.label)
                .font(.scaled("Inter-Regular", size: 13))
                .foregroundStyle(Color.accentInk)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(Color.accent)
                .clipShape(RoundedRectangle(cornerRadius: 999))
            Text("From your season months, \(range). Changes on its own.")
                .styled(.body)
                .foregroundStyle(Color.ink3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(phase.label), from your season months, \(range)")
        .accessibilityIdentifier("season-derived-\(sport.slug)")
    }
}
