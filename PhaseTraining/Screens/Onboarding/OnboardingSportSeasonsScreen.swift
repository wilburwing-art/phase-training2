// OnboardingSportSeasonsScreen.swift — per-sport season picker.
//
// For each sport in draft.sports, show the SeasonPhase chips (writes
// draft.seasonsBySport[sport]) and an optional season months picker (writes
// draft.seasonMonthsBySport[sport]). Once a sport has months, a derived row
// replaces its chips: the phase then follows the calendar. Leaving months
// alone costs no tap.
//
// Edge cases:
//  - draft.sports empty → show one "default" picker for general fitness; writes
//    to draft.defaultSeason. Lets no-sport users still set context.
//  - default season is always shown at the bottom for fall-through cases (e.g.
//    sports added later via Profile would inherit it).

import SwiftUI

struct OnboardingSportSeasonsScreen: View {
    @Binding var draft: TrainingMemory
    let onNext: () -> Void
    let onBack: () -> Void

    var body: some View {
        OnboardingScaffold(
            step: .sportSeasons,
            title: "When are you in season?",
            subtitle: subtitleText,
            onNext: onNext,
            onBack: onBack
        ) {
            VStack(alignment: .leading, spacing: 22) {
                if draft.sports.isEmpty {
                    defaultSeasonPicker
                } else {
                    perSportPickers
                    Divider().background(Color.lineSoft)
                    defaultSeasonPicker
                }
                Divider().background(Color.lineSoft)
                goalSection
                if showSupport {
                    Divider().background(Color.lineSoft)
                    // Pre-selected with the sport's default, so leaving it
                    // costs no tap.
                    VStack(alignment: .leading, spacing: 10) {
                        OnboardingSectionLabel(text: "How do you ski?")
                        SkiDisciplinePicker(selection: draft.primaryVariant,
                                            onPick: { draft.skiDiscipline = $0 },
                                            idPrefix: "onboarding-discipline")
                    }
                    Divider().background(Color.lineSoft)
                    supportSection
                }
            }
        }
    }

    /// The primary/support wedge is ski/board-primary + climbing-support, so
    /// this only appears for a ski/snow primary sport — the highest-intent
    /// moment to discover the two-sport feature.
    private var showSupport: Bool {
        SportProfile.of(draft.primarySport?.slug).supportFeature
    }

    private var supportSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("TRAIN TWO SPORTS?")
                .styled(.micro)
                .foregroundStyle(Color.accent)
            Text("If you climb through your ski off-season, tell us your weekly rhythm and we'll plan your ski training around it. Optional, and you can change it anytime.")
                .font(.scaled("Inter-Regular", size: 13))
                .foregroundStyle(Color.ink2)
                .fixedSize(horizontal: false, vertical: true)
            SupportPatternEditor(pattern: $draft.supportPattern, showBlurb: false)
        }
    }

    /// Rides on this step instead of earning its own: sport performance is
    /// pre-selected, so leaving it costs no tap. Only a tap marks the goal
    /// stated; an untouched default keeps its "we guessed" chip on Week.
    private var goalSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            OnboardingSectionLabel(text: "What are you training for?")
            VStack(spacing: 8) {
                ForEach(TrainingGoal.allCases) { goal in
                    OnboardingPickRow(
                        title: goal.label,
                        subtitle: goal.subtitle,
                        selected: draft.currentFocus == goal,
                        // Every phase: the season is picked on this same
                        // screen, so the current phase may still change.
                        action: { for phase in SeasonPhase.allCases { draft.setFocus(goal, for: phase) }; draft.markStated(.goal) },
                        a11yId: "onboarding-goal-\(goal.rawValue)"
                    )
                }
            }
            Text("Strength work follows this. Your season still sets the rest.")
                .styled(.body)
                .foregroundStyle(Color.ink3)
        }
    }

    private var subtitleText: String {
        if draft.sports.isEmpty {
            return "How are you training? Off-season builds the engine; in-season protects performance."
        }
        return "Different sports can be in different phases. Pick what fits each."
    }

    private var perSportPickers: some View {
        VStack(spacing: 16) {
            ForEach(draft.sports) { sport in
                VStack(alignment: .leading, spacing: 8) {
                    Text(sport.name.uppercased())
                        .styled(.micro)
                        .foregroundStyle(Color.ink3)
                    if let months = draft.seasonMonthsBySport[sport] {
                        DerivedSeasonRow(sport: sport, phase: draft.season(for: sport), months: months)
                    } else {
                        SeasonChipRow(
                            selection: draft.seasonsBySport[sport] ?? draft.defaultSeason,
                            onPick: { draft.seasonsBySport[sport] = $0 }
                        )
                    }
                    SeasonMonthsPicker(
                        sport: sport,
                        months: draft.seasonMonthsBySport[sport],
                        onChange: { draft.setSeasonMonths($0, for: sport) }
                    )
                }
            }
        }
    }

    private var defaultSeasonPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(draft.sports.isEmpty ? "TRAINING PHASE" : "OTHERWISE / DEFAULT")
                .styled(.micro)
                .foregroundStyle(Color.ink3)
            SeasonChipRow(
                selection: draft.defaultSeason,
                onPick: { draft.defaultSeason = $0 }
            )
        }
    }
}

private struct SeasonChipRow: View {
    let selection: SeasonPhase
    let onPick: (SeasonPhase) -> Void

    var body: some View {
        WrappingFlow(spacing: 6) {
            ForEach(SeasonPhase.allCases) { phase in
                OnboardingChip(
                    label: phase.label,
                    selected: selection == phase,
                    action: { onPick(phase) }
                )
            }
        }
    }
}

#Preview("With sports") {
    @Previewable @State var draft: TrainingMemory = {
        var m = TrainingMemory()
        m.sports = [
            Sport.catalog.first { $0.slug == "climbing" }!,
            Sport.catalog.first { $0.slug == "alpine-skiing" }!
        ]
        return m
    }()
    return OnboardingSportSeasonsScreen(draft: $draft, onNext: {}, onBack: {})
}

#Preview("No sports") {
    @Previewable @State var draft = TrainingMemory()
    return OnboardingSportSeasonsScreen(draft: $draft, onNext: {}, onBack: {})
}
