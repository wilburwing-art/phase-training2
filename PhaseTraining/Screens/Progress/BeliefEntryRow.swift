// BeliefEntryRow.swift — the Progress row that opens "What I believe about
// you", or the paywall when UserModelEntitlement is gated and the user is
// not Pro. Reads the Pro mirror through @AppStorage, like CoachSettingsRow.

import SwiftUI

struct BeliefEntryRow: View {
    @AppStorage(CoachEntitlement.proKey) private var proEntitled: Bool = false
    @State private var presentingPage = false
    @State private var presentingPaywall = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("What I believe about you")
                        .styled(.body)
                        .foregroundStyle(Color.ink)
                    Text(subtitle)
                        .font(.monoXS)
                        .foregroundStyle(Color.ink3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .scaledSystemFont(12, weight: .semibold)
                    .foregroundStyle(Color.ink3)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.surface))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.line, lineWidth: 0.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(isLocked ? "Opens the Pro subscription" : "Opens what the app has learned about your training")
        .accessibilityIdentifier("progress-belief-row")
        .sheet(isPresented: $presentingPage) {
            BeliefScreen()
        }
        .sheet(isPresented: $presentingPaywall) {
            PaywallView()
        }
    }

    private var requirePro: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-test-require-pro") { return true }
        #endif
        return UserModelEntitlement.proRequired
    }

    private var isLocked: Bool {
        UserModelEntitlement.destination(pro: proEntitled, requirePro: requirePro) == .paywall
    }

    private var subtitle: String {
        isLocked ? "Pro" : "How you recover, which days you train, and how sure the app is"
    }

    private func open() {
        switch UserModelEntitlement.destination(pro: proEntitled, requirePro: requirePro) {
        case .page: presentingPage = true
        case .paywall: presentingPaywall = true
        }
    }
}
