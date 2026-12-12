// BeliefScreen.swift — "What I believe about you" (PLAN-user-model.md
// Phase 4). Form, recovery speed and the days you keep (backlog
// 2026-12-user-model 4.2). The model is computed once per open.

import Charts
import SwiftUI

struct BeliefScreen: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var planStore: PlanStore
    @EnvironmentObject private var memoryStore: MemoryStore
    @State private var model: BeliefScreenModel?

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
        .task {
            model = planStore.beliefScreenModel(memory: memoryStore.memory)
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
