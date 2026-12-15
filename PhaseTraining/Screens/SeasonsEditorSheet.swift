// SeasonsEditorSheet.swift — per-sport season + default-season picker.
//
// Lifted out of ProfileScreen during the Option-C condense pass. Per sport,
// either the manual phase chips or, once the sport has season months, a
// derived row (the phase then follows the calendar), followed by the months
// picker. The peak-date row appears when the planner phase counts down to a
// date, or when a sport without months is set to .eventPrep by hand.

import SwiftUI

struct SeasonsEditorSheet: View {
    @EnvironmentObject private var store: MemoryStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                Color.bg.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if store.memory.sports.isEmpty {
                            sectionLabel("DEFAULT")
                            seasonChips(
                                selected: store.memory.defaultSeason,
                                onPick: { s in pickDefaultSeason(s) },
                                idSlug: "default"
                            )
                        } else {
                            ForEach(store.memory.sports) { sport in
                                VStack(alignment: .leading, spacing: 6) {
                                    sectionLabel(sport.name.uppercased())
                                    if let months = store.memory.seasonMonthsBySport[sport] {
                                        DerivedSeasonRow(
                                            sport: sport,
                                            phase: store.memory.season(for: sport),
                                            months: months
                                        )
                                    } else {
                                        seasonChips(
                                            selected: store.memory.seasonsBySport[sport] ?? store.memory.defaultSeason,
                                            onPick: { s in pickSportSeason(sport: sport, season: s) },
                                            idSlug: sport.slug
                                        )
                                    }
                                    SeasonMonthsPicker(
                                        sport: sport,
                                        months: store.memory.seasonMonthsBySport[sport],
                                        onChange: { m in
                                            store.update { $0.setSeasonMonths(m, for: sport) }
                                        }
                                    )
                                    .padding(.top, 4)
                                }
                            }
                            sectionLabel("OTHERWISE")
                                .padding(.top, 4)
                            seasonChips(
                                selected: store.memory.defaultSeason,
                                onPick: { s in pickDefaultSeason(s) },
                                idSlug: "default"
                            )
                        }
                        if let phase = targetDatePhase {
                            peakDateRow(label: phase.targetDateLabel.uppercased())
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 18)
                    .padding(.bottom, 32)
                }
            }
            .navigationTitle("Seasons")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(Color.accent)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Color.bg)
        .preferredColorScheme(.dark)
    }

    /// Stamp `phaseStartedAt` whenever the planner-active season actually
    /// changes — the SeasonPhaseBadge reads this to render "Week N". A tap
    /// that re-picks the same chip leaves the stamp alone so the user can
    /// re-open the sheet without resetting their counter.
    private func pickDefaultSeason(_ season: SeasonPhase) {
        let prevPlanner = store.memory.seasonForPlanner
        store.update { mem in
            mem.defaultSeason = season
            if mem.seasonForPlanner != prevPlanner {
                mem.phaseStartedAt = Date()
            }
        }
    }

    private func pickSportSeason(sport: Sport, season: SeasonPhase) {
        let prevPlanner = store.memory.seasonForPlanner
        store.update { mem in
            mem.seasonsBySport[sport] = season
            if mem.seasonForPlanner != prevPlanner {
                mem.phaseStartedAt = Date()
            }
        }
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .styled(.micro)
            .foregroundStyle(Color.ink3)
            .accessibilityAddTraits(.isHeader)
    }

    /// Which phase the date row serves, or nil when nothing counts down.
    /// The planner phase wins (off-/pre-season read the date as the season
    /// opener, event prep as the peak); otherwise any sport in event prep
    /// keeps the row visible, as it did before off-/pre-season joined. A
    /// sport with season months ignores its manual entry, so only sports
    /// without months count here. With months on the primary sport the
    /// timeline turns the date into event prep, and event prep can no longer
    /// be picked by hand, so the row always shows.
    private var targetDatePhase: SeasonPhase? {
        let mem = store.memory
        if let primary = mem.primarySport, mem.seasonMonthsBySport[primary] != nil {
            return .eventPrep
        }
        let planner = mem.seasonForPlanner
        if planner.countsDownToTarget { return planner }
        let manualEventPrep = mem.seasonsBySport.contains {
            $0.value == .eventPrep && mem.seasonMonthsBySport[$0.key] == nil
        }
        if mem.defaultSeason == .eventPrep || manualEventPrep { return .eventPrep }
        return nil
    }

    private func peakDateRow(label: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionLabel(label)
                .padding(.top, 4)
            // An unset peak date must LOOK unset. Binding `get:` to `?? Date()`
            // rendered today's date as though it were chosen, and the Clear
            // button keyed off `peakDate != nil` so it stayed hidden — a user
            // in Event Prep opened Seasons, saw a plausible date already
            // filled in, closed the sheet, and peakDate was still nil, so the
            // taper never engaged. It also made "my event IS today"
            // unsettable, since picking the shown value changes nothing.
            HStack {
                if let peak = store.memory.peakDate {
                    DatePicker(
                        "Peak date",
                        selection: Binding(
                            get: { peak },
                            set: { newDate in store.update { $0.peakDate = newDate } }
                        ),
                        in: Date()...,
                        displayedComponents: .date
                    )
                    .labelsHidden()
                    Button("Clear") { store.update { $0.peakDate = nil } }
                        .styled(.micro)
                        .foregroundStyle(Color.ink3)
                } else {
                    Text("Not set")
                        .styled(.body)
                        .foregroundStyle(Color.ink3)
                    Spacer()
                    Button("Set date") {
                        store.update { $0.peakDate = Calendar.current.startOfDay(for: Date()) }
                    }
                    .styled(.micro)
                    .foregroundStyle(Color.accent)
                }
            }
        }
    }

    private func seasonChips(selected: SeasonPhase, onPick: @escaping (SeasonPhase) -> Void, idSlug: String) -> some View {
        WrappingFlow(spacing: 6) {
            ForEach(SeasonPhase.allCases) { phase in
                OnboardingChip(
                    label: phase.label,
                    selected: selected == phase,
                    action: { onPick(phase) },
                    a11yId: "season-chip-\(idSlug)-\(phase.rawValue)"
                )
            }
        }
    }
}
