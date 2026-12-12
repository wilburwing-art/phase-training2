// BeliefScreen.swift — "What I believe about you" (PLAN-user-model.md
// Phase 4). The sheet chrome only; the form, recovery and adherence
// sections arrive with backlog 2026-12-user-model 4.2.

import SwiftUI

struct BeliefScreen: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                Color.bg.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        Text("What the app has learned from your logged sessions: how fast you recover, which days you train, and how sure it is of each.")
                            .styled(.body)
                            .foregroundStyle(Color.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .navigationTitle("What I believe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.bg, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.foregroundStyle(Color.accent)
                }
            }
        }
        .accessibilityIdentifier("belief-screen")
    }
}
