// YearCalendarCard.swift: "Your year" on Progress. The next twelve months as
// one strip of phase blocks with the planned deload weeks under it, then one
// row per block naming the phase, its focus and its dates. A block, in the
// strip or the list, opens the phase sheet. Color never
// stands alone: every swatch in the strip is repeated beside its row.
//
// Reads the primary sport's season months from MemoryStore and the deload
// projection from PlanStore (`projectedArc`). The deload marks assume each
// planned week is kept, and the legend says so.

import SwiftUI

struct YearCalendarCard: View {
    /// Replaces the card's own Seasons sheet when the card sits in a sheet.
    var onEditMonths: (() -> Void)?

    @EnvironmentObject private var memoryStore: MemoryStore
    @EnvironmentObject private var planStore: PlanStore
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var presentingEditor = false
    @State private var phaseSheet: PhaseSheetItem?

    /// The block a sheet was opened for. Holds the phase and its date line,
    /// not the block index, which moves when the months change.
    private struct PhaseSheetItem: Identifiable {
        let phase: SeasonPhase
        let dateLine: String
        var id: String { phase.rawValue }
    }

    private static let barHeight: CGFloat = 22
    private static let laneHeight: CGFloat = 8
    private static let stripHeight: CGFloat = 54

    var body: some View {
        let model = YearCalendarModel(
            memory: memoryStore.memory,
            arc: planStore.projectedArc(weeks: 54),  // the most weeks a 12-month window touches
            today: Date())

        VStack(alignment: .leading, spacing: 12) {
            titleRow(model)
            strip(model)
                .frame(height: Self.stripHeight)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(model.blocks.enumerated()), id: \.offset) { index, block in
                    blockRow(block, index: index, model: model)
                }
            }
            if !model.deloadWeekStarts.isEmpty {
                legend
            }
            editButton(model)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.surface)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.line, lineWidth: 0.5)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("year-calendar-card")
        .sheet(isPresented: $presentingEditor) {
            SeasonsEditorSheet().environmentObject(memoryStore)
        }
        .sheet(item: $phaseSheet) { item in
            PhaseSheet(phase: item.phase, dateLine: item.dateLine).environmentObject(memoryStore)
        }
    }

    // MARK: - Title

    private func titleRow(_ model: YearCalendarModel) -> some View {
        HStack {
            Text("YOUR YEAR")
                .styled(.micro)
                .foregroundStyle(Color.ink3)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if model.hasSeasonMonths, let sport = memoryStore.memory.primarySport {
                Text(sport.shortName.uppercased())
                    .styled(.micro)
                    .foregroundStyle(Color.ink3)
                    .lineLimit(1)
            }
        }
    }

    // MARK: - Strip

    private func strip(_ model: YearCalendarModel) -> some View {
        GeometryReader { geo in
            let width = geo.size.width
            let laneTop = Self.barHeight + 4
            let lineHeight = Self.barHeight + 4 + Self.laneHeight
            ZStack(alignment: .topLeading) {
                ForEach(Array(model.blocks.enumerated()), id: \.offset) { _, block in
                    let x = model.fraction(of: block.start) * width
                    let w = (model.fraction(of: block.end) - model.fraction(of: block.start)) * width
                    Button { open(block, in: model) } label: {
                        swatch(block.phase, radius: 4)
                            .frame(width: max(w - 2, 1), height: Self.barHeight)
                    }
                    .buttonStyle(.plain)
                    .offset(x: x)
                }
                ForEach(Array(model.deloadWeekStarts.enumerated()), id: \.offset) { _, weekStart in
                    let x = model.fraction(of: weekStart) * width
                    deloadMark
                        .offset(x: x, y: laneTop)
                        .allowsHitTesting(false)
                }
                ZStack {
                    Rectangle().fill(Color.bg).frame(width: 4)
                    Rectangle().fill(Color.ink).frame(width: 2)
                }
                .frame(height: lineHeight)
                .offset(x: model.todayFraction * width - 2)
                .allowsHitTesting(false)
                ForEach(Array(model.monthStarts.enumerated()), id: \.offset) { _, monthStart in
                    Text(monthInitial(monthStart, model: model))
                        .font(.scaled("Inter-Regular", size: 10))
                        // Twelve initials share the card's width, so growth stops
                        // before they collide. The rows below carry the dates.
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .foregroundStyle(Color.ink3)
                        .fixedSize()
                        .offset(x: model.fraction(of: monthStart) * width + 1,
                                y: lineHeight + 6)
                        .allowsHitTesting(false)
                }
            }
            .frame(width: width, height: geo.size.height, alignment: .topLeading)
        }
    }

    private func monthInitial(_ monthStart: Date, model: YearCalendarModel) -> String {
        let symbols = model.calendar.veryShortStandaloneMonthSymbols
        let month = model.calendar.component(.month, from: monthStart)
        guard symbols.indices.contains(month - 1) else { return "" }
        return symbols[month - 1]
    }

    private var deloadMark: some View {
        Capsule()
            .fill(Color.ink2)
            .frame(width: 5, height: Self.laneHeight)
    }

    @ViewBuilder
    private func swatch(_ phase: SeasonPhase, radius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        switch phase {
        case .inSeason:    shape.fill(Color.accent)
        case .preSeason:   shape.fill(Color.accentDim)
        case .offSeason:   shape.fill(Color.elevated).overlay(shape.strokeBorder(Color.lineStrong, lineWidth: 1))
        case .eventPrep:   shape.fill(Color.ink2)
        case .maintenance: shape.fill(Color.lineStrong)
        }
    }

    // MARK: - Rows

    private func open(_ block: YearCalendarModel.Block, in model: YearCalendarModel) {
        phaseSheet = PhaseSheetItem(phase: block.phase, dateLine: model.dateLine(for: block))
    }

    private func blockRow(_ block: YearCalendarModel.Block, index: Int,
                          model: YearCalendarModel) -> some View {
        Button { open(block, in: model) } label: {
            Group {
                if typeSize.isAccessibilitySize {
                    // The text needs the card's full width to keep its words
                    // whole, so the marks sit on a line above it.
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 10) {
                            rowSwatch(block.phase)
                            if block.isCurrent { nowPill }
                            Spacer(minLength: 4)
                            rowChevron
                        }
                        rowText(block, model: model)
                    }
                } else {
                    HStack(alignment: .top, spacing: 10) {
                        rowSwatch(block.phase)
                            .padding(.top, 3)
                        rowText(block, model: model)
                        Spacer(minLength: 4)
                        if block.isCurrent {
                            nowPill
                                .padding(.top, 2)
                        }
                        rowChevron
                            .padding(.top, 5)
                    }
                }
            }
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.accessibilityLabel(for: block))
        .accessibilityHint("Opens the phase and its focus")
        .accessibilityIdentifier("year-calendar-block-\(index)")
    }

    private func rowSwatch(_ phase: SeasonPhase) -> some View {
        swatch(phase, radius: 3)
            .frame(width: 14, height: 14)
    }

    private func rowText(_ block: YearCalendarModel.Block, model: YearCalendarModel) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            (Text(block.phase.compactLabel).foregroundStyle(Color.ink)
                + Text("  \(block.focus.label)").foregroundStyle(Color.ink2))
                .styled(.body)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Text(model.dateLine(for: block))
                .styled(.body)
                .foregroundStyle(Color.ink2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var nowPill: some View {
        Text("NOW")
            .styled(.micro)
            .foregroundStyle(Color.accentInk)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.accent)
            .clipShape(Capsule())
    }

    private var rowChevron: some View {
        Image(systemName: "chevron.right")
            .scaledSystemFont(10, weight: .semibold)
            .foregroundStyle(Color.ink3)
    }

    private var legend: some View {
        HStack(spacing: 8) {
            deloadMark
            Text("Deload week, if you keep each planned week")
                .styled(.body)
                .foregroundStyle(Color.ink2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Edit

    private func editButton(_ model: YearCalendarModel) -> some View {
        Button {
            if let onEditMonths { onEditMonths() } else { presentingEditor = true }
        } label: {
            HStack(spacing: 4) {
                Text(editTitle(model))
                    .styled(.body)
                    .foregroundStyle(Color.accent)
                    .multilineTextAlignment(.leading)
                Image(systemName: "chevron.right")
                    .scaledSystemFont(10, weight: .semibold)
                    .foregroundStyle(Color.accent)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("year-calendar-edit-months")
    }

    private func editTitle(_ model: YearCalendarModel) -> String {
        if memoryStore.memory.primarySport == nil { return "Set your season phase" }
        return model.hasSeasonMonths ? "Edit season months" : "Set your season months"
    }
}

// MARK: - Previews

private func yearCalendarPreview(suite: String, months: SeasonMonths?) -> some View {
    let defaults = UserDefaults(suiteName: suite)!
    defaults.removePersistentDomain(forName: suite)
    let memory = MemoryStore(defaults: defaults)
    if let ski = Sport.catalog.first(where: { $0.slug == "alpine-skiing" }) {
        memory.update { m in
            m.sports = [ski]
            m.primarySport = ski
            if let months { m.seasonMonthsBySport[ski] = months }
        }
    }
    return YearCalendarCard()
        .environmentObject(memory)
        .environmentObject(PlanStore(defaults: defaults))
        .padding()
        .background(Color.bg)
        .preferredColorScheme(.dark)
}

#Preview("Months set") {
    yearCalendarPreview(suite: "YearCalendarCard.preview.months",
                        months: SeasonMonths(startMonth: 12, endMonth: 3))
}

#Preview("No months") {
    yearCalendarPreview(suite: "YearCalendarCard.preview.none", months: nil)
}
