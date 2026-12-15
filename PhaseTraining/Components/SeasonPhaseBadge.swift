// SeasonPhaseBadge.swift: the Week header pill that names the phase the
// planner trains in and its focus ("Off-season · Muscle size"). The focus
// shows only when it is not sport performance.
//
// A tap opens YearCalendarSheet, the Progress year card in a sheet, so the
// phase, its focus and the season months are one tap from the Week tab. The
// sheet is used because Progress can show "Nothing yet." to a new user and a
// tab switch could land without the calendar.
//
// Reads TrainingMemory.seasonForPlanner and TrainingMemory.currentFocus.

import SwiftUI

struct SeasonPhaseBadge: View {
    @EnvironmentObject private var memory: MemoryStore
    @EnvironmentObject private var planStore: PlanStore
    @State private var presentingYear = false
    @State private var presentingSeasons = false
    /// Set when the year sheet closes to edit the months.
    @State private var opensSeasonsNext = false

    /// Surface the badge is placed on ("today" / "progress" / "week"). Keeps
    /// the accessibility identifier unique per instance so a UI test (or a
    /// layout that ever stacks two badges) can't get an ambiguous match.
    var surface: String = "today"

    var body: some View {
        Button { presentingYear = true } label: {
            compactBody
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("season-phase-badge-\(surface)")
        .accessibilityLabel(accessibilityLabel)
        .accessibilityHint("Opens your year")
        .sheet(isPresented: $presentingYear, onDismiss: {
            if opensSeasonsNext {
                opensSeasonsNext = false
                presentingSeasons = true
            }
        }) {
            YearCalendarSheet(onEditMonths: {
                opensSeasonsNext = true
                presentingYear = false
            })
            .environmentObject(memory)
            .environmentObject(planStore)
        }
        // Presented here once the year sheet is gone: opened from inside it,
        // the month menus do not open.
        .sheet(isPresented: $presentingSeasons) {
            SeasonsEditorSheet().environmentObject(memory)
        }
    }

    // MARK: - Compact pill (Week tab header)

    private var compactBody: some View {
        HStack(spacing: 4) {
            Image(systemName: phaseIcon)
                .scaledSystemFont(10, weight: .medium)
            Text(Self.label(phase: phase, focus: focus))
                .font(.monoXS)
        }
        .foregroundStyle(Color.accent)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color.accentWash)
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Color.accentBorder, lineWidth: 0.5)
        )
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    // MARK: - Derived strings

    private var phase: SeasonPhase { memory.memory.seasonForPlanner }
    private var focus: TrainingGoal { memory.memory.currentFocus }

    /// "Off-season · Muscle size". Sport performance is the default focus and
    /// adds nothing, so the phase stands alone.
    static func label(phase: SeasonPhase, focus: TrainingGoal) -> String {
        guard focus != .sportPerformance else { return phase.compactLabel }
        return "\(phase.compactLabel) · \(focus.label)"
    }

    private var phaseIcon: String {
        switch phase {
        case .offSeason:   return "snowflake"
        case .preSeason:   return "leaf"
        case .inSeason:    return "flame"
        case .eventPrep:   return "flag.checkered"
        case .maintenance: return "infinity"
        }
    }

    private var accessibilityLabel: String {
        guard focus != .sportPerformance else { return phase.label }
        return "\(phase.label), \(focus.label) focus"
    }
}

#Preview("Compact") {
    let defaults = UserDefaults(suiteName: "SeasonPhaseBadge.preview.compact")!
    let store = MemoryStore(defaults: defaults)
    store.update { mem in
        mem.defaultSeason = .preSeason
        mem.phaseStartedAt = Calendar.current.date(byAdding: .day, value: -21, to: Date())
    }
    return SeasonPhaseBadge()
        .environmentObject(store)
        .environmentObject(PlanStore(defaults: defaults))
        .padding()
        .background(Color.bg)
        .preferredColorScheme(.dark)
}
