// OpenSettingsButton.swift — the way back to the iOS Settings page for this
// app from a permission that is switched off (Music, Calendar, Live Activities).

import SwiftUI
import UIKit

enum SystemSettings {
    @MainActor
    static func open() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}

struct OpenSettingsButton: View {
    let id: String

    var body: some View {
        Button("Open Settings") { SystemSettings.open() }
            .styled(.monoXS)
            .foregroundStyle(Color.accentInk)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.accent)
            .clipShape(Capsule())
            .accessibilityIdentifier(id)
    }
}
