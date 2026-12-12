// UserModelEntitlement.swift — the Pro gate for the "What I believe about
// you" page (PLAN-user-model.md, Phase 0 "Paywall", answered 2026-12-02: A).
// Same shape as SupportEntitlement: its own switch, the shared Pro mirror
// (`CoachEntitlement.proKey`), held open until App Store products exist.

import Foundation

enum UserModelEntitlement {
    /// The monetization switch for the belief page. False = ships free.
    /// True = the Progress row routes non-subscribers to PaywallView.
    /// Flips in the same build as `SupportEntitlement.proRequired`; the
    /// flip-day checklist lives there.
    static let proRequired = false

    /// Where the Progress row sends the user.
    enum Destination: Equatable {
        case page
        case paywall
    }

    /// Pure gate, parameterized so tests exercise both sides of the switch.
    static func unlocked(pro: Bool, requirePro: Bool = proRequired) -> Bool {
        pro || !requirePro
    }

    static func destination(pro: Bool, requirePro: Bool = proRequired) -> Destination {
        unlocked(pro: pro, requirePro: requirePro) ? .page : .paywall
    }

    /// The Pro half for non-view call sites; reads the coach's mirror.
    static func proSatisfied(defaults: UserDefaults = .standard,
                             requirePro: Bool = proRequired) -> Bool {
        unlocked(pro: defaults.bool(forKey: CoachEntitlement.proKey), requirePro: requirePro)
    }
}
