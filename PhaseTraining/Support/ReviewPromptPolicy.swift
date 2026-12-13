// ReviewPromptPolicy.swift — when to ask for an App Store review.
//
// Prompt once after the third completed week, at most once per app version.
// A completed week is a past-week row with at least one logged training day.

import Foundation

struct ReviewPromptPolicy {
    static let promptVersionKey = "pt_review_prompt_version"
    static let minimumCompletedWeeks = 3

    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    static func shouldPrompt(completedWeeks: Int,
                             appVersion: String,
                             lastPromptedVersion: String?) -> Bool {
        completedWeeks >= minimumCompletedWeeks && lastPromptedVersion != appVersion
    }

    static func completedWeeks(snapshots: [WeekPlanSnapshot],
                               sessions: [SavedSession],
                               today: Date = Date(),
                               calendar: Calendar = .current) -> Int {
        PastWeeksSummary.rows(snapshots: snapshots, sessions: sessions,
                              today: today, calendar: calendar, limit: Int.max)
            .filter { $0.done > 0 }
            .count
    }

    func shouldPrompt(completedWeeks: Int, appVersion: String) -> Bool {
        Self.shouldPrompt(completedWeeks: completedWeeks,
                          appVersion: appVersion,
                          lastPromptedVersion: defaults.string(forKey: Self.promptVersionKey))
    }

    func markPrompted(appVersion: String) {
        defaults.set(appVersion, forKey: Self.promptVersionKey)
    }
}
