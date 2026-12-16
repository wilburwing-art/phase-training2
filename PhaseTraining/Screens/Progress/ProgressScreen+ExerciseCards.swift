// ProgressScreen+ExerciseCards.swift — per-exercise trends + activity feed.
//
// Split out of ProgressScreen.swift (architecture item 9, pure move): the
// per-exercise sparkline card, PR feed, recent feedback, and recent sessions
// cards. Card-entry vars are internal (referenced from `content` in the main
// file); everything else stays private to this file.
//
// Architecture item 8: the series aggregation (topExerciseSeries +
// SparkPoint/ExerciseSeries) moved to Data/ProgressAggregates.swift — cards
// read the memoized `aggregates` instead of walking savedSessions /
// replaying allPersonalRecords per render. ProgressCharts.swift's
// ExerciseSparkline now takes `[ProgressAggregates.SparkPoint]`.

import SwiftUI

extension ProgressScreen {

    // MARK: - Per-exercise PR card

    /// HANDOFF §4: replaces the bespoke per-exercise row + ad-hoc card chrome
    /// with TileList + ExerciseTile (.sparkline trailing). Card title moves
    /// to TileList's eyebrow row, dropping the local `card(title:)` wrapper.
    var perExerciseCard: some View {
        let series = aggregates.topExercises
        if series.isEmpty {
            return AnyView(
                card(title: "TOP EXERCISES") {
                    Text("Log weighted sets to see per-exercise trends.")
                        .font(.monoXS)
                        .foregroundStyle(Color.ink3)
                }
            )
        }
        return AnyView(
            VStack(alignment: .leading, spacing: 8) {
                TileList(label: "TOP EXERCISES", count: series.count) {
                    ForEach(series, id: \.name) { s in
                        // A tap opens the exercise's detail sheet, where the
                        // Your strength card lives.
                        Button {
                            liftDetail = ExerciseLookupCache.shared.exercise(forName: s.name)
                        } label: {
                            ExerciseTile(
                                vm: .init(
                                    leading: .none,
                                    title: s.name,
                                    meta: "\(formatBigNum(s.latest)) \(s.unit)\(estimateSuffix(s.name))\(prDateSuffix(s.lastPRDate))",
                                    trailing: .sparkline(
                                        points: normalizedPoints(s.points),
                                        pr: isWithin14Days(s.lastPRDate),
                                        anchors: taggedAnchors(for: s.points)
                                    )
                                ),
                                density: .flat
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityValue(exerciseTrendSpoken(s))
                        .accessibilityIdentifier("progress-top-exercise-\(s.name)")
                    }
                }
                Button {
                    showingAllLifts = true
                } label: {
                    HStack(spacing: 4) {
                        Text("See all lifts")
                            .styled(.micro)
                            .foregroundStyle(Color.accent)
                        Image(systemName: "chevron.right")
                            .scaledSystemFont(10, weight: .semibold)
                            .foregroundStyle(Color.accent)
                    }
                }
                .buttonStyle(.plain)
                .padding(.leading, 14)
                .accessibilityIdentifier("progress-see-all-lifts")
                // The history check used to live only under a CSV import, so a
                // lifter logging in the app never saw its typo flags, breaks or
                // personal detraining rate. Shown when it has something to say.
                if let summary = HistoryCheckRow.summary(store.historyProfile.audit, onlyWhenNotable: true) {
                    Button {
                        showingHistoryCheck = true
                    } label: {
                        HStack(spacing: 4) {
                            Text("History check · \(summary)")
                                .styled(.micro)
                                .foregroundStyle(Color.ink2)
                                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                                .multilineTextAlignment(.leading)
                            Image(systemName: "chevron.right")
                                .scaledSystemFont(10, weight: .semibold)
                                .foregroundStyle(Color.ink2)
                        }
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, 14)
                    .accessibilityIdentifier("progress-history-check")
                }
            }
        )
    }

    /// " · est max 246 lbs" from the history profile, matching the Your
    /// strength card; empty when the profile has no estimate.
    private func estimateSuffix(_ name: String) -> String {
        guard let p = store.historyProfile.profile(forExerciseNamed: name),
              let summary = ExerciseStrengthSummary(profile: p, defaultReps: nil,
                                                    usesImperial: memoryStore.memory.usesImperial, now: Date())
        else { return "" }
        return " · est max \(summary.estimate)"
    }

    /// "up 10 lb over 6 sessions"; empty for fewer than two points.
    private func exerciseTrendSpoken(_ s: ProgressAggregates.ExerciseSeries) -> String {
        guard let first = s.points.first?.weight, let last = s.points.last?.weight,
              s.points.count >= 2 else { return "" }
        let whole = first.truncatingRemainder(dividingBy: 1) == 0 && last.truncatingRemainder(dividingBy: 1) == 0
        let change = ChartSpeech.change(from: first, to: last, unit: s.unit, decimals: whole ? 0 : 1)
        return "\(change) over \(s.points.count) sessions"
    }

    /// Convert per-session SparkPoints (date, weight) to a normalized 0..1
    /// series for `ExerciseTile.sparkline`. A series with no spread renders
    /// flat through the MIDDLE of the tile, not pinned to the bottom edge.
    private func normalizedPoints(_ pts: [ProgressAggregates.SparkPoint]) -> [Double] {
        ProgressStats.normalizedPoints(pts)
    }

    /// Indices into the series whose sessions carry a tag. The series points
    /// are per-session (same ordering as the normalized array), so anchor
    /// matching is by session start time.
    private func taggedAnchors(for pts: [ProgressAggregates.SparkPoint]) -> Set<Int> {
        guard !pts.isEmpty else { return [] }
        let taggedStartTimes = Set(
            store.savedSessions
                .filter { !$0.sessionTags.isEmpty }
                .map(\.startTime)
        )
        guard !taggedStartTimes.isEmpty else { return [] }
        var anchors = Set<Int>()
        for (i, p) in pts.enumerated() where taggedStartTimes.contains(p.date) {
            anchors.insert(i)
        }
        return anchors
    }

    private func prDateSuffix(_ date: Date?) -> String {
        guard let date else { return "" }
        return " · PR \(daysAgo(date))"
    }

    private func isWithin14Days(_ date: Date?) -> Bool {
        ProgressStats.isWithinDays(14, of: date, now: Date())
    }

    // MARK: - PR feed

    var prFeedCard: some View {
        let prs = aggregates.personalRecords.prefix(10)
        return card(title: "RECENT PRs") {
            if prs.isEmpty {
                Text("No PRs yet. Beat any prior set to land one.")
                    .font(.monoXS)
                    .foregroundStyle(Color.ink3)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(prs.enumerated()), id: \.offset) { idx, pr in
                        prRow(pr)
                        if idx < prs.count - 1 {
                            Rectangle()
                                .fill(Color.lineSoft)
                                .frame(height: 0.5)
                        }
                    }
                }
            }
        }
    }

    private func prRow(_ pr: PersonalRecord) -> some View {
        let line = ProgressStats.prFeedLine(pr, usesImperial: memoryStore.memory.usesImperial)
        // At accessibility sizes the date goes under the load, so the name
        // gets the full width and wraps.
        let stacks = typeSize.isAccessibilitySize
        let layout = stacks
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
            : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            VStack(alignment: .leading, spacing: 3) {
                Text(pr.exerciseName)
                    .font(.scaled("Inter-Regular", size: 13))
                    .foregroundStyle(Color.ink)
                    .lineLimit(stacks ? nil : 1)
                HStack(spacing: 6) {
                    Text(line.load)
                        .font(.monoXS)
                        .foregroundStyle(Color.accent)
                    if let gain = line.gain {
                        Text(gain)
                            .font(.monoXS)
                            .foregroundStyle(Color.ok)
                    } else {
                        Text("first")
                            .font(.monoXS)
                            .foregroundStyle(Color.ink3)
                    }
                }
            }
            if !stacks { Spacer(minLength: 8) }
            Text(daysAgo(pr.date))
                .font(.monoXS)
                .foregroundStyle(Color.ink3)
        }
        .frame(maxWidth: stacks ? .infinity : nil, alignment: .leading)
        .padding(.vertical, 10)
    }

    // MARK: - Recent feedback

    var feedbackCard: some View {
        let recent = Array(memoryStore.memory.feedback.suffix(10).reversed())
        return card(title: "RECENT FEEDBACK") {
            if recent.isEmpty {
                Text("None yet. After a workout, tap Log how this felt (Add details for your coach when the coach is on).")
                    .font(.monoXS)
                    .foregroundStyle(Color.ink3)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(recent.enumerated()), id: \.element.id) { idx, entry in
                        feedbackRow(entry)
                        if idx < recent.count - 1 {
                            Rectangle()
                                .fill(Color.lineSoft)
                                .frame(height: 0.5)
                        }
                    }
                }
            }
        }
    }

    private func feedbackRow(_ entry: FeedbackEntry) -> some View {
        // At accessibility sizes the difficulty, hurt areas, note and date
        // stack, and the text wraps in full.
        let stacks = typeSize.isAccessibilitySize
        let layout = stacks
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 10))
        let tags = stacks
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 6))
        return layout {
            VStack(alignment: .leading, spacing: 3) {
                tags {
                    if let d = entry.difficulty {
                        difficultyChip(d)
                    }
                    if !entry.hurtAreas.isEmpty {
                        Text("HURT: \(entry.hurtAreas.joined(separator: ", "))")
                            .styled(.micro)
                            .foregroundStyle(Color.danger)
                            .lineLimit(stacks ? nil : 1)
                            .accessibilityIdentifier("recent-feedback-hurt")
                    }
                }
                if let n = entry.notes, !n.isEmpty {
                    Text(n)
                        .font(.scaled("Inter-Regular", size: 12))
                        .foregroundStyle(Color.ink2)
                        .lineLimit(stacks ? nil : 2)
                        .accessibilityIdentifier("recent-feedback-note")
                }
            }
            if !stacks { Spacer(minLength: 8) }
            Text(daysAgo(entry.date))
                .font(.monoXS)
                .foregroundStyle(Color.ink3)
                .accessibilityIdentifier("recent-feedback-date")
        }
        .frame(maxWidth: stacks ? .infinity : nil, alignment: .leading)
        .padding(.vertical, 10)
    }

    // MARK: - Weekly check-ins

    var checkInsCard: some View {
        let all = CheckInHistory.rows(memoryStore.memory.weeklyCheckIns)
        let shown = showAllCheckIns ? all : Array(all.prefix(4))
        return card(title: "WEEKLY CHECK-INS") {
            if all.isEmpty {
                Text("None yet. Plan next week on the Week tab to start one.")
                    .font(.monoXS)
                    .foregroundStyle(Color.ink3)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { idx, row in
                        checkInRow(row)
                        if idx < shown.count - 1 {
                            Rectangle()
                                .fill(Color.lineSoft)
                                .frame(height: 0.5)
                        }
                    }
                    if all.count > 4 {
                        Button(showAllCheckIns ? "Show fewer" : "Show all (\(all.count))") {
                            showAllCheckIns.toggle()
                        }
                        .font(.scaled("Inter-Regular", size: 12))
                        .foregroundStyle(Color.ink2)
                        .padding(.top, 10)
                    }
                }
            }
        }
        .accessibilityIdentifier("progress-check-ins")
    }

    private func checkInRow(_ row: CheckInHistoryRow) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                if let r = row.rating {
                    difficultyChip(r)
                }
                Text("WEEK OF \(Self.checkInDateText(row.weekStart).uppercased())")
                    .styled(.micro)
                    .foregroundStyle(Color.ink3)
            }
            if let i = row.intent {
                Text(i)
                    .font(.scaled("Inter-Regular", size: 12))
                    .foregroundStyle(Color.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let n = row.notes {
                Text(n)
                    .font(.scaled("Inter-Regular", size: 12))
                    .foregroundStyle(Color.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 10)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(CheckInHistory.spoken(row, dateText: Self.checkInDateText))
    }

    private static func checkInDateText(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).day())
    }

    private func difficultyChip(_ d: String) -> some View {
        let (label, bg, fg): (String, Color, Color) = {
            switch d {
            case "too_easy": return ("TOO EASY", Color.ok.opacity(0.85), Color.accentInk)
            case "right":    return ("RIGHT",    Color.accent,           Color.accentInk)
            case "too_hard": return ("TOO HARD", Color.danger.opacity(0.9), Color.accentInk)
            default:         return (d.uppercased(), Color.elevated, Color.ink2)
            }
        }()
        return Text(label)
            .styled(.micro)
            .foregroundStyle(fg)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(bg)
            .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    // MARK: - Recent sessions card

    /// Replaces the old History tab that hung off TodayScreen. Shows the
    /// last N sessions inline with a "See all" link that opens the full
    /// HistoryScreen as a sheet. Keeps Progress as the home for past
    /// activity instead of orphaning it on a Today affordance.
    var recentSessionsCard: some View {
        let recent = aggregates.recentSessions
        return card(title: "RECENT SESSIONS") {
            if recent.isEmpty {
                Text("Complete a workout and it'll show up here.")
                    .font(.monoXS)
                    .foregroundStyle(Color.ink3)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(recent.enumerated()), id: \.element.id) { idx, session in
                        sessionRow(session)
                        if idx < recent.count - 1 {
                            Rectangle()
                                .fill(Color.lineSoft)
                                .frame(height: 0.5)
                        }
                    }
                }

                Button {
                    showingHistory = true
                } label: {
                    HStack(spacing: 4) {
                        Text("See all sessions")
                            .styled(.micro)
                            .foregroundStyle(Color.accent)
                        Image(systemName: "chevron.right")
                            .scaledSystemFont(10, weight: .semibold)
                            .foregroundStyle(Color.accent)
                    }
                }
                .buttonStyle(.plain)
                .padding(.top, 6)
                .accessibilityIdentifier("progress-see-all-sessions")
            }
        }
    }

    private func sessionRow(_ session: SavedSession) -> some View {
        // At accessibility sizes the date, name and duration stack, so the
        // date leaves its fixed column and the name wraps.
        let stacks = typeSize.isAccessibilitySize
        let layout = stacks
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
            : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            Text(SessionRowMeta.monthDayLabel(session.endTime).uppercased())
                .font(.monoXS)
                .foregroundStyle(Color.ink3)
                .frame(width: stacks ? nil : 56, alignment: .leading)
                .accessibilityIdentifier("recent-session-date")
            Text(session.name)
                .font(.scaled("Inter-Regular", size: 13))
                .foregroundStyle(Color.ink)
                .lineLimit(stacks ? nil : 1)
                .accessibilityIdentifier("recent-session-name")
            if !stacks { Spacer(minLength: 6) }
            Text(session.importSource == nil
                 ? SessionRowMeta.durationLabel(session.duration, style: .spelled)
                 : "Imported")
                .font(.monoXS)
                .foregroundStyle(Color.ink3)
        }
        .frame(maxWidth: stacks ? .infinity : nil, alignment: .leading)
        .padding(.vertical, 10)
    }

    // MARK: - Helpers

    private func daysAgo(_ date: Date) -> String {
        ProgressStats.daysAgo(date, now: Date())
    }
}
