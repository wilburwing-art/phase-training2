// CheckInMissedScreen.swift — pre-step: read what changed after missed days.
//
// This screen writes nothing. The foreground autopilot
// (`PlanStore.autoApplyMissedReshuffles`, called from `PhaseTrainingApp` and
// `RootTabView`) is the writer of lift misses; undo lives on the Week tab.
// Pending sport misses are listed and not logged (as "Skip for now" did
// before); detection reads only the current plan, so they leave the list when
// the week rolls over.

import SwiftUI

struct CheckInMissedScreen: View {
    @EnvironmentObject private var planStore: PlanStore

    let onNext: () -> Void
    let onClose: () -> Void

    var body: some View {
        let misses = planStore.checkInMisses()
        let moves = planStore.autoMoves()
        CheckInScaffold(
            step: .missed,
            title: "Last week.",
            subtitle: "What changed after missed days.",
            nextLabel: "Continue",
            nextEnabled: true,
            onNext: onNext,
            onBack: nil,
            onClose: onClose
        ) {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(misses.resolved.enumerated()), id: \.element.id) { n, entry in
                    row(title: title(weekday: entry.date, plannedTitle: entry.plannedTitle, kind: entry.plannedKind),
                        detail: detail(for: entry, moves: moves))
                        .accessibilityIdentifier("checkin-missed-row-\(n)")
                }
                ForEach(Array(misses.pending.enumerated()), id: \.element.id) { i, day in
                    row(title: title(weekday: day.date, plannedTitle: day.title, kind: day.kind),
                        detail: day.kind == .lift
                            ? "Moves after your workout ends."
                            : "Sport days stay where they are.")
                        .accessibilityIdentifier("checkin-missed-row-\(misses.resolved.count + i)")
                }
                if misses.isEmpty {
                    Text("Nothing outstanding.")
                        .styled(.body)
                        .foregroundStyle(Color.ink3)
                }
            }
        }
    }

    private func row(title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "calendar.badge.exclamationmark")
                .scaledSystemFont(14, weight: .semibold, within: 16)
                .foregroundStyle(Color.accent)
                .frame(width: 16, alignment: .center)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .styled(.body)
                    .foregroundStyle(Color.ink)
                Text(detail)
                    .styled(.monoXS)
                    .foregroundStyle(Color.ink2)
            }
            Spacer(minLength: 4)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.surface)
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.line, lineWidth: 0.5)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func title(weekday date: Date, plannedTitle: String?, kind: DayKind) -> String {
        "Missed \(Self.weekdayFormatter.string(from: date))'s \(plannedTitle ?? kind.label)"
    }

    private func detail(for entry: MissedWorkoutEntry, moves: [UUID: PlanStore.AutoMove]) -> String {
        guard let auto = entry.auto else { return "" }
        if auto.movedDayId == nil {
            return "Not moved this week, so it stays skipped."
        }
        if auto.undoneAt != nil {
            guard let moved = auto.movedTo else { return "Moved, then put back." }
            return "Moved to \(Self.weekdayFormatter.string(from: moved)), then put back."
        }
        guard case .reshuffledTo(let to) = entry.resolution else { return "" }
        let name = Self.weekdayFormatter.string(from: to)
        let canUndo = moves.values.first(where: { $0.entryId == entry.id })?.canUndo ?? false
        return canUndo ? "Moved to \(name). Undo on the Week tab." : "Moved to \(name)."
    }

    private static let weekdayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "EEEE"
        return f
    }()
}
