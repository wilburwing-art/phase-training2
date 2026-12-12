// BeliefScreen.swift — "What I believe about you" (PLAN-user-model.md
// Phase 4). Form, recovery speed and the days you keep (backlog
// 2026-12-user-model 4.2). The model is computed once per open and again
// after a correction is added or deleted (4.4).

import Charts
import SwiftUI

struct BeliefScreen: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var planStore: PlanStore
    @EnvironmentObject private var memoryStore: MemoryStore
    @State private var model: BeliefScreenModel?
    @State private var showingCorrectionSheet = false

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
                        if let model {
                            formSection(model)
                            recoverySection(model)
                            adherenceSection(model)
                            liftTrendSection(model)
                            scorecardSection(model)
                            correctionsSection(model)
                        } else {
                            ProgressView().frame(maxWidth: .infinity)
                        }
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
        .task { rebuildModel() }
        .sheet(isPresented: $showingCorrectionSheet) {
            CorrectionSheet { start, end, reason in
                planStore.addCorrection(start: start, end: end, reason: reason)
                rebuildAfterCorrection()
            }
        }
    }

    private func rebuildModel() {
        model = planStore.beliefScreenModel(memory: memoryStore.memory)
    }

    /// After a correction changes, show the list now and the refitted
    /// recovery speed once the detached strength fit writes.
    private func rebuildAfterCorrection() {
        rebuildModel()
        guard let task = planStore.strengthFitTask else { return }
        Task { @MainActor in
            await task.value
            rebuildModel()
        }
    }

    // MARK: - Sections

    private func header(_ title: String) -> some View {
        Text(title).styled(.micro).foregroundStyle(Color.ink3)
    }

    private func emptyLine(_ text: String) -> some View {
        Text(text)
            .styled(.body)
            .foregroundStyle(Color.ink2)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) { content() }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.surface)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.line, lineWidth: 0.5))
            .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func tag(_ text: String) -> some View {
        Text(text.uppercased()).styled(.micro).foregroundStyle(Color.ink3)
    }

    private func formSection(_ model: BeliefScreenModel) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            header("FORM")
            if model.form.allSatisfy({ $0.value == nil }) {
                emptyLine("No logged training yet. Form appears once a session or workout is logged.")
            } else {
                ForEach(model.form, id: \.quality) { row in
                    card {
                        HStack {
                            Text(row.quality.rawValue.capitalized).styled(.displayS).foregroundStyle(Color.ink)
                            Spacer()
                            Text(row.word).styled(.monoS).foregroundStyle(Color.ink)
                            tag(row.source == .learned ? "learned" : "default")
                        }
                        Text("\(row.loadDays) days of load").styled(.body).foregroundStyle(Color.ink2)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("belief-form-\(row.quality.rawValue)")
                }
            }
        }
    }

    private func days(_ value: Double, range: ClosedRange<Double>?) -> String {
        var text = "\(Int(value.rounded())) days"
        if let range {
            text += " (\(Int(range.lowerBound.rounded())) to \(Int(range.upperBound.rounded())) days)"
        }
        return text
    }

    private func recoverySection(_ model: BeliefScreenModel) -> some View {
        let r = model.recovery
        return VStack(alignment: .leading, spacing: 10) {
            header("RECOVERY SPEED")
            card {
                Text("Fitness lasts \(days(r.fitnessDays, range: r.fitnessRange))")
                    .styled(.monoS).foregroundStyle(Color.ink)
                Text("Fatigue lasts \(days(r.fatigueDays, range: r.fatigueRange))")
                    .styled(.monoS).foregroundStyle(Color.ink)
                Text(r.detail).styled(.body).foregroundStyle(Color.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("belief-recovery")
        }
    }

    private func statusText(_ status: BeliefScreenModel.AdherenceStatus) -> String {
        switch status {
        case .kept:   return "Kept"
        case .faded:  return "Fades"
        case .tooFew: return "Too few"
        }
    }

    private func adherenceRow(_ row: BeliefScreenModel.AdherenceRow, id: String) -> some View {
        card {
            HStack {
                Text(row.label).styled(.displayS).foregroundStyle(Color.ink)
                Spacer()
                tag(statusText(row.status))
            }
            Text(row.reason).styled(.body).foregroundStyle(Color.ink2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(id)
    }

    private func adherenceSection(_ model: BeliefScreenModel) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            header("WHEN YOU TRAIN")
            if model.pooled.samples == 0 {
                emptyLine("No planned days logged yet. Which days you keep shows up after a few weeks.")
            } else {
                Text("\(model.pooled.happened) of \(model.pooled.samples) planned days kept")
                    .styled(.monoM).foregroundStyle(Color.ink)
                ForEach(model.weekdays, id: \.label) { row in
                    adherenceRow(row, id: "belief-weekday-\(row.label)")
                }
                ForEach(model.lengths, id: \.label) { row in
                    let bucket = row.label.split(separator: " ").first.map { $0.lowercased() } ?? row.label
                    adherenceRow(row, id: "belief-length-\(bucket)")
                }
                if !model.weakSlots.isEmpty {
                    header("Slots the planner moves work away from")
                    ForEach(Array(model.weakSlots.enumerated()), id: \.offset) { _, weak in
                        card {
                            Text(weak.reason).styled(.body).foregroundStyle(Color.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private func liftTrendSection(_ model: BeliefScreenModel) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            header("LIFT TRENDS")
            ForEach(model.liftTrends, id: \.lift) { row in
                card {
                    Text(row.lift.label).styled(.displayS).foregroundStyle(Color.ink)
                    if let gateText = row.gateText {
                        Text(gateText).styled(.body).foregroundStyle(Color.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        trendChart(row)
                        if let caption = row.caption {
                            Text(caption).styled(.body).foregroundStyle(Color.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("belief-lift-\(row.lift.rawValue)")
            }
        }
    }

    private func scorecardSection(_ model: BeliefScreenModel) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            header("SCORECARD")
            Text(model.scorecardSummary).styled(.body).foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)
            if model.runningMAE.count >= 2 {
                maeChart(model.runningMAE, unit: model.liftTrends.first?.unit ?? "lb")
            }
            if model.scorecardWeeks.isEmpty {
                emptyLine("No test weeks yet. Turn on Test weeks in Profile to check the trend against a real top set.")
            } else {
                ForEach(model.scorecardWeeks) { week in
                    card {
                        Text("Week of \(week.weekStart.formatted(.dateTime.month(.abbreviated).day()))")
                            .styled(.displayS).foregroundStyle(Color.ink)
                        ForEach(week.tests) { test in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(test.lift.label).styled(.micro).foregroundStyle(Color.ink3)
                                Text(test.text).styled(.body).foregroundStyle(Color.ink2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("belief-scorecard-test-\(test.lift.rawValue)")
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("belief-scorecard-week-\(Self.weekId(week.weekStart))")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("belief-scorecard")
    }

    private static func weekId(_ date: Date) -> String {
        let f = DateFormatter()
        f.calendar = Calendar.current
        f.timeZone = Calendar.current.timeZone
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    private func maeChart(_ points: [BeliefScreenModel.RunningMAEPoint], unit: String) -> some View {
        Chart {
            ForEach(points) { p in
                LineMark(x: .value("date", p.date), y: .value("error", p.trendMAE),
                         series: .value("series", "Trend"))
                    .foregroundStyle(by: .value("line", "Trend"))
                    .lineStyle(StrokeStyle(lineWidth: 2, lineJoin: .round))
                LineMark(x: .value("date", p.date), y: .value("error", p.lastValueMAE),
                         series: .value("series", "Last lift"))
                    .foregroundStyle(by: .value("line", "Last lift"))
                    .lineStyle(StrokeStyle(lineWidth: 2, lineJoin: .round, dash: [4, 3]))
            }
        }
        .chartForegroundStyleScale(["Trend": Color.accent, "Last lift": Color.ink2])
        .chartLegend(position: .bottom, alignment: .leading)
        .chartYScale(domain: .automatic(includesZero: true))
        .frame(height: 140)
        .accessibilityLabel(maeChartLabel(points, unit: unit))
    }

    private func maeChartLabel(_ points: [BeliefScreenModel.RunningMAEPoint], unit: String) -> String {
        guard let last = points.last else { return "Running error chart" }
        return "Running error chart. Trend off by about \(Int(last.trendMAE.rounded())) \(unit), "
            + "last lift off by about \(Int(last.lastValueMAE.rounded())) \(unit), over \(last.pairs) checks."
    }

    private func correctionsSection(_ model: BeliefScreenModel) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            header("CORRECTIONS")
            if model.corrections.isEmpty {
                emptyLine("No weeks excluded. Mark a sick or travel week so the fits skip it.")
            } else {
                ForEach(model.corrections) { correction in
                    let range = Self.rangeText(correction)
                    card {
                        HStack {
                            Text("\(range) · \(correction.reason.label)")
                                .styled(.body).foregroundStyle(Color.ink)
                            Spacer()
                            Button {
                                planStore.removeCorrection(id: correction.id)
                                rebuildAfterCorrection()
                            } label: {
                                Image(systemName: "trash").foregroundStyle(Color.ink2)
                            }
                            .accessibilityLabel("Delete correction \(range)")
                        }
                    }
                    .accessibilityIdentifier("belief-correction-\(correction.id.uuidString)")
                }
            }
            Button("That week was off") { showingCorrectionSheet = true }
                .foregroundStyle(Color.accent)
                .accessibilityIdentifier("belief-add-correction")
        }
    }

    static func rangeText(_ correction: ModelCorrection) -> String {
        let style = Date.FormatStyle.dateTime.month(.abbreviated).day()
        return "\(correction.start.formatted(style)) to \(correction.end.formatted(style))"
    }

    private func trendChart(_ row: BeliefScreenModel.LiftTrendRow) -> some View {
        Chart {
            ForEach(row.band) { b in
                AreaMark(x: .value("date", b.date), yStart: .value("low", b.low), yEnd: .value("high", b.high),
                         series: .value("series", "band"))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(Color.accent.opacity(0.18))
                LineMark(x: .value("date", b.date), y: .value("predicted", b.mid),
                         series: .value("series", "predicted"))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(Color.accent)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, lineJoin: .round, dash: [4, 3]))
            }
            ForEach(row.points) { p in
                PointMark(x: .value("date", p.date), y: .value("logged", p.value))
                    .foregroundStyle(Color.ink)
                    .symbolSize(24)
            }
        }
        .chartYScale(domain: .automatic(includesZero: false))
        .frame(height: 140)
        .accessibilityLabel(trendChartLabel(row))
    }

    private func trendChartLabel(_ row: BeliefScreenModel.LiftTrendRow) -> String {
        var parts = ["\(row.lift.label) trend chart"]
        if let p = row.points.last {
            parts.append("Latest logged estimate \(Int(p.value.rounded())) \(row.unit)")
        }
        if let b = row.band.last {
            parts.append("Latest prediction \(Int(b.mid.rounded())) \(row.unit), range \(Int(b.low.rounded())) to \(Int(b.high.rounded()))")
        }
        return parts.joined(separator: ". ")
    }
}

/// Start, end and reason for a new correction (4.4).
private struct CorrectionSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onSave: (Date, Date, CorrectionReason) -> Void
    @State private var start = Calendar.current.date(byAdding: .day, value: -6, to: Date()) ?? Date()
    @State private var end = Date()
    @State private var reason: CorrectionReason = .illness

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Start", selection: $start, in: ...Date(), displayedComponents: .date)
                DatePicker("End", selection: $end, in: ...Date(), displayedComponents: .date)
                Picker("Reason", selection: $reason) {
                    ForEach(CorrectionReason.allCases, id: \.self) { reason in
                        Text(reason.label).tag(reason)
                    }
                }
            }
            .navigationTitle("That week was off")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(start, end, reason)
                        dismiss()
                    }
                }
            }
        }
    }
}
