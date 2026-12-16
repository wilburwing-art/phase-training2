// ProgressScreen+StatCards.swift — stat strip + weekly sessions/volume cards.
//
// Split out of ProgressScreen.swift (architecture item 9, pure move): the
// stat strip, the two weekly charts, and the bucketing/streak helpers they
// read. Card-entry vars are internal (referenced from `content` in the main
// file); everything else stays private to this file.
//
// Architecture item 8: the weeklyBuckets walk moved to ProgressAggregates —
// cards read the memoized buckets via `aggregates`. The this-week / streak /
// PRs·30d helpers stay render-time (they depend on the current Date and the
// weekly target, which aren't cache-keyed) but now read the cached byWeek
// grouping and PR list instead of walking savedSessions.

import SwiftUI

extension ProgressScreen {

    // MARK: - Stat strip

    var statStrip: some View {
        let agg = aggregates
        let target = max(memoryStore.memory.liftDaysPerWeek, 1)
        let thisWeek = sessionsThisWeekCount(byWeek: agg.sessionCountByWeekStart)
        let streak = currentWeeklyTargetStreak(target: target, byWeek: agg.sessionCountByWeekStart)
        let prsThisMonth = prsInLastDays(30, in: agg.personalRecords)
        let total = agg.totalSessions
        // One row of four at the usual sizes, two rows of two once the labels
        // outgrow a quarter of the width.
        let pairs = typeSize >= .xLarge
            ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return pairs {
            HStack(spacing: 8) {
                statCell(label: "WEEK", spoken: "This week", value: "\(thisWeek)", sub: "/ \(target)", emphasised: thisWeek >= target)
                statCell(label: "STREAK", spoken: "Streak", value: "\(streak)", sub: streak == 1 ? "wk" : "wks", emphasised: streak > 0)
            }
            HStack(spacing: 8) {
                statCell(label: "PRs 30D", spoken: "Personal records, last 30 days", value: "\(prsThisMonth)", sub: nil, emphasised: prsThisMonth > 0)
                statCell(label: "TOTAL", spoken: "Total sessions", value: "\(total)", sub: nil, emphasised: false)
            }
        }
    }

    private func statCell(label: String, spoken: String, value: String, sub: String?, emphasised: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .styled(.micro)
                .foregroundStyle(Color.ink3)
                .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.scaled("SpaceGrotesk-SemiBold", size: 26))
                    .tracking(-0.025 * 26)
                    .foregroundStyle(emphasised ? Color.accent : Color.ink)
                if let sub {
                    Text(sub)
                        .font(.monoXS)
                        .foregroundStyle(Color.ink3)
                }
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.surface)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.line, lineWidth: 0.5)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10))
        // VoiceOver: "SESSIONS" / "12" / "this month" as three elements says
        // nothing. One element, label then value then qualifier.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(spoken), \(value)\(sub.map { ", \($0)" } ?? "")")
    }

    // MARK: - Sessions per week

    var sessionsCard: some View {
        let buckets = aggregates.sessionsPerWeek
        let target = max(memoryStore.memory.liftDaysPerWeek, 1)
        let maxVal = max(buckets.max() ?? 0, target + 1)
        return card(title: "SESSIONS / WEEK") {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .bottom, spacing: 6) {
                        ForEach(buckets.indices, id: \.self) { i in
                            sessionBar(count: buckets[i], maxCount: maxVal, target: target)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(height: 88)
                    HStack {
                        Text("\(Self.weeks)w ago")
                            .font(.monoXS)
                            .foregroundStyle(Color.ink3)
                        Spacer()
                        if !typeSize.isAccessibilitySize {
                            sessionsTargetLabel(target)
                            Spacer()
                        }
                        Text("this week")
                            .font(.monoXS)
                            .foregroundStyle(Color.ink3)
                    }
                    if typeSize.isAccessibilitySize {
                        sessionsTargetLabel(target)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Sessions per week")
                .accessibilityValue(weeklySpoken(buckets.map(Double.init), target: target) { "\(Int($0))" })
                .accessibilityChartDescriptor(
                    weeklyDescriptor(buckets.map(Double.init), target: target, title: "Sessions per week",
                                     yTitle: "Sessions", isBar: true) { "\(Int($0))" }
                )
                // The mood payoff, reflected back. Nil until three sessions
                // carry a mood, so the card is unchanged for an older history.
                if let mood = aggregates.moodAfter {
                    Text(mood.line)
                        .font(.monoXS)
                        .foregroundStyle(mood.mostlyBetter ? Color.accent : Color.ink3)
                        .padding(.top, 2)
                        .accessibilityIdentifier("progress-mood-after")
                }
            }
        }
    }

    private func sessionsTargetLabel(_ target: Int) -> some View {
        Text("target: \(target)/wk")
            .font(.monoXS)
            .foregroundStyle(Color.ink3)
    }

    private func sessionBar(count: Int, maxCount: Int, target: Int) -> some View {
        GeometryReader { geo in
            let h = geo.size.height
            let fillH = h * CGFloat(count) / CGFloat(maxCount)
            let targetY = h - h * CGFloat(target) / CGFloat(maxCount)
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.elevated)
                RoundedRectangle(cornerRadius: 4)
                    .fill(count >= target ? Color.accent : Color.accentDim)
                    .frame(height: max(fillH, count == 0 ? 0 : 2))
                Rectangle()
                    .fill(Color.accent.opacity(0.4))
                    .frame(height: 0.5)
                    .offset(y: -(h - targetY))
            }
        }
    }

    // MARK: - Planned versus done

    @ViewBuilder
    var pastWeeksCard: some View {
        let rows = PastWeeksSummary.rows(snapshots: planStore.pastPlans,
                                         sessions: sessions,
                                         limit: Self.weeks)
        if rows.isEmpty {
            EmptyView()
        } else {
            card(title: "PLANNED / DONE") {
                Group {
                    if typeSize.isAccessibilitySize {
                        pastWeeksList(rows)
                    } else {
                        pastWeeksColumns(rows)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Planned versus done")
                .accessibilityValue(PastWeeksSummary.spoken(rows))
                .accessibilityIdentifier("progress-past-weeks")
            }
        }
    }

    private func pastWeeksColumns(_ rows: [PastWeekRow]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 6) {
                ForEach(rows) { row in
                    VStack(spacing: 4) {
                        pastWeekBar(row)
                            .frame(height: 70)
                        Text(pastWeekCount(row))
                            .font(.monoXS)
                            .foregroundStyle(Color.ink3)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            HStack {
                Text("\(rows.count)w ago")
                    .font(.monoXS)
                    .foregroundStyle(Color.ink3)
                Spacer()
                Text("last week")
                    .font(.monoXS)
                    .foregroundStyle(Color.ink3)
            }
        }
    }

    /// Accessibility sizes: one line per week, oldest first, so each count
    /// shows in full beside its bar.
    private func pastWeeksList(_ rows: [PastWeekRow]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(rows.count)w ago")
                .font(.monoXS)
                .foregroundStyle(Color.ink3)
            Grid(horizontalSpacing: 12, verticalSpacing: 8) {
                ForEach(rows) { row in
                    GridRow {
                        pastWeekBar(row, axis: .horizontal)
                            .frame(height: 16)
                        Text(pastWeekCount(row))
                            .font(.monoXS)
                            .foregroundStyle(Color.ink3)
                            .fixedSize()
                            .gridColumnAlignment(.trailing)
                    }
                }
            }
            Text("last week")
                .font(.monoXS)
                .foregroundStyle(Color.ink3)
        }
    }

    private func pastWeekCount(_ row: PastWeekRow) -> String {
        row.planned == 0 ? "rest" : "\(row.done)/\(row.planned)"
    }

    private func pastWeekBar(_ row: PastWeekRow, axis: Axis = .vertical) -> some View {
        GeometryReader { geo in
            let length = axis == .vertical ? geo.size.height : geo.size.width
            let fill = max(length * CGFloat(min(row.ratio, 1)), row.done == 0 ? 0 : 2)
            ZStack(alignment: axis == .vertical ? .bottom : .leading) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.elevated)
                RoundedRectangle(cornerRadius: 4)
                    .fill(row.planned > 0 && row.done >= row.planned ? Color.accent : Color.accentDim)
                    .frame(width: axis == .horizontal ? fill : nil,
                           height: axis == .vertical ? fill : nil)
            }
        }
    }

    // MARK: - Volume trend

    var volumeCard: some View {
        // Warmup sets excluded — VOLUME / WEEK reflects working sets only
        // (the walk lives in ProgressAggregates).
        let agg = aggregates
        let volumes = agg.weeklyVolume
        let useSetCount = volumes.allSatisfy { $0 == 0 }
        let series: [Double] = useSetCount ? agg.weeklySetCounts : volumes
        let maxVal = max(series.max() ?? 0, 1)
        return card(title: useSetCount ? "SETS / WEEK" : "VOLUME / WEEK") {
            let spokenTitle = useSetCount ? "Sets per week" : "Volume per week"
            VStack(alignment: .leading, spacing: 10) {
                LineSpark(points: series, maxValue: maxVal)
                    .frame(height: 70)
                HStack {
                    Text("0")
                        .font(.monoXS)
                        .foregroundStyle(Color.ink3)
                    Spacer()
                    Text(formatBigNum(series.last ?? 0))
                        .font(.monoXS)
                        .foregroundStyle(series.last ?? 0 > 0 ? Color.accent : Color.ink3)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spokenTitle)
            .accessibilityValue(weeklySpoken(series, target: nil) { ChartSpeech.wholeNumber($0) })
            .accessibilityChartDescriptor(
                weeklyDescriptor(series, target: nil, title: spokenTitle, yTitle: spokenTitle,
                                 isBar: false) { ChartSpeech.wholeNumber($0) }
            )
        }
    }

    // MARK: - Weekly chart speech

    private func weeklySpoken(_ values: [Double], target: Int?, format: (Double) -> String) -> String {
        ChartSpeech.weeklyValue(values, target: target, format: format) ?? ""
    }

    private func weeklyDescriptor(_ values: [Double], target: Int?, title: String, yTitle: String,
                                  isBar: Bool, format: (Double) -> String) -> SeriesChartDescriptor {
        let labels = ChartSpeech.weekLabels(count: values.count)
        return SeriesChartDescriptor(
            title: title,
            summary: ChartSpeech.weeklyValue(values, target: target, format: format),
            xTitle: "Week",
            yTitle: yTitle,
            points: zip(labels, values).map { .init(x: .category($0), y: $1, spoken: format($1)) },
            isBar: isBar
        )
    }

    // MARK: - Stat helpers
    //
    // weeklyBuckets / startOfWeek moved to ProgressAggregates (item 8); the
    // three render-time helpers moved to Data/ProgressStats.swift. They stay
    // OUT of the aggregates cache because they mix cached data with inputs
    // that aren’t cache-keyed (current Date, weekly target) — and they moved
    // out of this file because, as private View methods calling `Date()`
    // inline, they could not be tested without flaking across a Monday
    // midnight. See ProgressStatStripTests.
    //
    // The wrappers below supply the one render-time input and nothing else.

    private func sessionsThisWeekCount(byWeek: [Date: Int]) -> Int {
        ProgressStats.sessionsThisWeekCount(byWeek: byWeek, now: Date())
    }

    private func currentWeeklyTargetStreak(target: Int, byWeek: [Date: Int]) -> Int {
        ProgressStats.currentWeeklyTargetStreak(target: target, byWeek: byWeek, now: Date())
    }

    private func prsInLastDays(_ days: Int, in records: [PersonalRecord]) -> Int {
        ProgressStats.prsInLastDays(days, in: records, now: Date())
    }
}
