// ShortcutTip.swift — one-time tip that names the Siri phrase for logging a
// set. The rule is a pure decision over UserDefaults so it tests without UI.

import Foundation
import SwiftUI
import TipKit

enum ShortcutTipRule {
    /// `pt_` prefix so Erase All Data's sweep (`MemoryStore.wipeAllUserData`) clears it.
    static let dismissedKey = "pt_tip_siri_shortcut_dismissed"
    static let sessionThreshold = 3

    static func shouldShow(completedSessions: Int,
                           defaults: UserDefaults = .standard) -> Bool {
        completedSessions >= sessionThreshold && !defaults.bool(forKey: dismissedKey)
    }

    static func markDismissed(defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: dismissedKey)
    }
}

struct ShortcutTip: Tip {
    /// The first `LogSetIntent` phrase in `PhaseShortcuts`, with the display name filled in.
    static let phrase = "Log a set in Phase Training"

    var title: Text { Text("Log sets by voice") }
    var message: Text? { Text("Say \"\(Self.phrase)\"") }
    var image: Image? { Image(systemName: "mic") }
}
