// SeasonPhaseBadge.swift — the missing namesake-on-screen.
//
// SeasonPhase drives the planner (TrainingMemory.seasonForPlanner) and is the
// pitch of the entire app, but before build 103 the user only saw it inside
// the Profile editor and weekly check-in. The Week header renders this
// one-line pill so "you're in Pre-Season, week 3" is visible there. Progress
// shows the year instead (Components/YearCalendarCard.swift).
//
// The pill is tap-to-edit: a tap pops the existing SeasonsEditorSheet.
//
// Reads TrainingMemory.seasonForPlanner plus the week's arc position from
// PlanStore (the same deload clock the planner and season engine use).

import SwiftUI

struct SeasonPhaseBadge: View {
    @EnvironmentObject private var memory: MemoryStore
    @EnvironmentObject private var planStore: PlanStore
    @State private var presentingEditor = false

    /// Surface the badge is placed on ("today" / "progress" / "week"). Keeps
    /// the accessibility identifier unique per instance so a UI test (or a
    /// layout that ever stacks two badges) can't get an ambiguous match.
    var surface: String = "today"

    var body: some View {
        Button { presentingEditor = true } label: {
            compactBody
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("season-phase-badge-\(surface)")
        .accessibilityLabel(accessibilityLabel)
        .sheet(isPresented: $presentingEditor) {
            SeasonsEditorSheet().environmentObject(memory)
        }
    }

    // MARK: - Compact pill (Week tab header)

    private var compactBody: some View {
        HStack(spacing: 4) {
            Image(systemName: phaseIcon)
                .scaledSystemFont(10, weight: .medium)
            Text(compactLabel)
                .font(.monoXS)
        }
        .foregroundStyle(compactTint)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(compactBg)
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(compactBorder, lineWidth: 0.5)
        )
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    /// Deload / taper / peak are the "warning" weeks that get the danger-family
    /// treatment. One bool drives all three pill slots so they can't drift.
    private var isWarningWeek: Bool {
        switch mesoStatus.state {
        case .deload, .taper, .peak: return true
        default:                     return false
        }
    }

    private var compactTint: Color { isWarningWeek ? Color.danger : Color.accent }
    private var compactBg: Color { isWarningWeek ? Color.danger.opacity(0.08) : Color.accentWash }
    private var compactBorder: Color { isWarningWeek ? Color.danger.opacity(0.35) : Color.accentBorder }

    // MARK: - Derived strings

    private var phase: SeasonPhase { memory.memory.seasonForPlanner }

    /// Mesocycle state — drives the deload/taper warning treatment.
    private var mesoStatus: MesocycleProgression.Status {
        MesocycleProgression.status(
            phase: phase,
            arc: planStore.arcPosition(),
            daysUntilPeak: memory.memory.daysUntilPeak
        )
    }

    /// Compact text — "Pre-season · DELOAD NEXT" or "Pre-season · wk 3".
    /// The deload-adjacent variants win the trailing segment so the user
    /// sees the warning even in the tightest pill placement.
    ///
    /// The "wk N" number is the build week (mesoStatus.weekOfCycle). Falls
    /// back to the absolute weeks-in-phase when no arc is known.
    private var compactLabel: String {
        switch mesoStatus.state {
        case .deload:           return "\(phase.label) · DELOAD"
        case .deloadNextWeek:   return "\(phase.label) · deload next"
        case .taper:            return "\(phase.label) · TAPER"
        case .peak:             return "\(phase.label) · PEAK"
        default:
            if let week = badgeWeekNumber {
                return "\(phase.label) · wk \(week)"
            }
            return phase.label
        }
    }

    /// Single source for the week number on the badge: the
    /// build week when the arc gives one, else the absolute weeks-in-phase.
    private var badgeWeekNumber: Int? {
        mesoStatus.weekOfCycle ?? memory.memory.weeksInCurrentPhase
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
        // Use the same cycle-relative week the visible text shows so VoiceOver
        // and the pill never disagree.
        if let week = badgeWeekNumber {
            return "\(phase.label), week \(week). Tap to edit."
        }
        return "\(phase.label). Tap to edit."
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
