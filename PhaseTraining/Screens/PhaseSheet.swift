// PhaseSheet.swift: one season phase and its focus. Opened from a block row
// or strip block on the Progress year card, and from the Week chip and the
// Plan setup row (for the phase the planner trains in).
//
// A pick sets the focus for that phase (`TrainingMemory.pickFocus`), which
// re-bands strength work in every season-engine session of the phase
// (`DemandScheme.scheme(for:progression:goal:)`). The model is built once when
// the sheet opens: its focus lookup queries coach.db, and the list must not
// lose a row after a pick.

import SwiftUI

struct PhaseSheet: View {
    let phase: SeasonPhase
    @EnvironmentObject private var store: MemoryStore
    @Environment(\.dismiss) private var dismiss
    @State private var model: PhaseSheetModel?
    private let dateLine: String?

    init(phase: SeasonPhase, dateLine: String?) {
        self.phase = phase
        self.dateLine = dateLine
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.bg.ignoresSafeArea()
                ScrollView {
                    if let model {
                        content(model)
                    }
                }
            }
            .navigationTitle(phase.label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(Color.accent)
                }
            }
        }
        .onAppear {
            if model == nil {
                model = PhaseSheetModel(phase: phase, memory: store.memory, dateLine: dateLine)
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Color.bg)
        .preferredColorScheme(.dark)
    }

    private func content(_ model: PhaseSheetModel) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if let line = model.dateLine {
                Text(line)
                    .styled(.body)
                    .foregroundStyle(Color.ink2)
                    .accessibilityIdentifier("phase-sheet-date-line")
            }
            sectionLabel("WHAT IT BUILDS")
            Text(model.objective)
                .styled(.body)
                .foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("phase-sheet-objective")
            sectionLabel("FOCUS")
                .padding(.top, 4)
            VStack(spacing: 8) {
                ForEach(model.focuses) { goal in
                    OnboardingPickRow(
                        title: goal.label,
                        subtitle: goal.subtitle,
                        selected: store.memory.focus(for: phase) == goal,
                        action: { store.update { $0.pickFocus(goal, for: phase) } },
                        a11yId: "goal-\(goal.rawValue)"
                    )
                }
            }
            Text(footnote(model))
                .styled(.body)
                .foregroundStyle(Color.ink3)
                .padding(.top, 6)
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 32)
    }

    private func footnote(_ model: PhaseSheetModel) -> String {
        var text = "Applies each time this phase comes around. Strength work follows the focus."
        if model.hidesSomeFocuses {
            text += " Other focuses show up when a routine fits your equipment and level."
        }
        return text
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .styled(.micro)
            .foregroundStyle(Color.ink3)
            .accessibilityAddTraits(.isHeader)
    }
}
