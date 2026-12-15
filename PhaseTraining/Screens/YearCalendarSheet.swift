// YearCalendarSheet.swift: the Progress year card in a sheet. Opened from the
// Week header badge so the phase, its focus and the season months are one tap
// away without leaving the Week tab.

import SwiftUI

struct YearCalendarSheet: View {
    /// Closes this sheet and opens the Seasons editor.
    let onEditMonths: () -> Void
    @EnvironmentObject private var memory: MemoryStore
    @EnvironmentObject private var planStore: PlanStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                Color.bg.ignoresSafeArea()
                ScrollView {
                    YearCalendarCard(onEditMonths: onEditMonths)
                        .environmentObject(memory)
                        .environmentObject(planStore)
                        .padding(.horizontal, 20)
                        .padding(.top, 18)
                        .padding(.bottom, 32)
                }
            }
            .navigationTitle("Your year")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(Color.accent)
                }
            }
        }
        .presentationDetents([.large])
        .presentationBackground(Color.bg)
        .preferredColorScheme(.dark)
    }
}
