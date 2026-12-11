// MiniWorkoutDiffCard.swift — Phase 13d inline workout-change preview.
//
// Sibling to MiniPlanDiffCard. Renders below the assistant bubble that
// produced a propose_workout_changes call. Resolves the proposal against
// today's DayPlan.generatedWorkout, shows changed exercises before/after,
// and routes Apply through PlanStore.applyAccepted(_:), which builds the diff
// again from the workout as it stands.
//
// When the user has started the card's day, Apply also edits the live
// session's changed rows and keeps every logged set.

import SwiftUI

struct MiniWorkoutDiffCard: View {
    let messageId: UUID
    let proposal: CoachWorkoutProposal

    @EnvironmentObject private var planStore: PlanStore
    @EnvironmentObject private var sessionStore: SessionStore
    @EnvironmentObject private var conv: CoachConversationStore

    @State private var diff: WorkoutDiff? = nil
    @State private var resolutionNote: String? = nil
    /// Latches on the first Apply tap; see `apply()`.
    @State private var isApplying = false

    var body: some View {
        MiniDiffCardChrome(
            icon: "figure.strengthtraining.traditional",
            status: chromeStatus,
            pendingLabel: "WORKOUT TWEAK",
            countLabel: "\(proposal.changes.count) change\(proposal.changes.count == 1 ? "" : "s")",
            reasoning: proposal.reasoning,
            canApply: canApply,
            onApply: apply,
            onReject: reject
        ) {
            if let d = diff {
                changedRows(diff: d)
                if d.isNoop {
                    Text("(No matching exercises in today's workout. Nothing to change.)")
                        .font(.monoXS)
                        .foregroundStyle(Color.ink3)
                }
            } else if let note = resolutionNote {
                Text(note)
                    .font(.monoXS)
                    .foregroundStyle(Color.danger)
            }
            if let day = Self.isoDay.date(from: proposal.dateString), sessionStore.activeSessionIsFor(day: day) {
                Text("You've started today's session. Applying will update your live exercises and keep any logged sets.")
                    .font(.monoXS)
                    .foregroundStyle(Color.ink3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear(perform: resolve)
        .onChange(of: planStore.plan) { resolve() }
    }

    // MARK: - Pieces

    private var chromeStatus: MiniDiffCardStatus {
        switch proposal.status {
        case .pending:  return .pending
        case .applied:  return .applied
        case .rejected: return .rejected
        }
    }

    private func changedRows(diff: WorkoutDiff) -> some View {
        let before = Dictionary(uniqueKeysWithValues: diff.before.exercises.map { ($0.id, $0) })
        let changed: [(GeneratedExercise?, GeneratedExercise)] = diff.after.exercises.compactMap { after in
            guard let priorOpt = before[after.id] else { return (nil, after) }
            return rowEqual(priorOpt, after) ? nil : (priorOpt, after)
        }
        return VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(changed.enumerated()), id: \.offset) { _, pair in
                row(before: pair.0, after: pair.1)
            }
        }
    }

    private func row(before: GeneratedExercise?, after: GeneratedExercise) -> some View {
        HStack(spacing: 8) {
            if let before {
                Text(short(before))
                    .font(.monoXS)
                    .foregroundStyle(Color.ink3)
                    .strikethrough(true, color: Color.ink3)
                    .lineLimit(1)
                Image(systemName: "arrow.right")
                    .scaledSystemFont(8, weight: .semibold)
                    .foregroundStyle(Color.ink3)
            }
            Text(short(after))
                .font(.monoXS)
                .foregroundStyle(Color.ink)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
    }

    // MARK: - Logic

    /// DateFormatter is expensive to allocate; resolve() runs on every card
    /// appearance and apply() on tap, both parsing the proposal's yyyy-MM-dd
    /// date string, so cache one instance.
    private static let isoDay: DateFormatter = DayKeyFormatter.iso

    private var canApply: Bool {
        guard proposal.status == .pending,
              let diff = diff,
              !diff.isNoop else { return false }
        return true
    }

    /// Resolves once per workout, as MiniPlanDiffCard does per plan. A pending
    /// card resolves again when the day's workout changed under it. A settled
    /// card keeps what it showed: `onAppear` re-fires after scrolling away and
    /// back, and a diff against the already-edited workout is a no-op.
    private func resolve() {
        if diff != nil || resolutionNote != nil {
            guard proposal.status == .pending, !isApplying else { return }
        }
        guard let plan = planStore.plan,
              let target = Self.isoDay.date(from: proposal.dateString) else {
            diff = nil
            resolutionNote = "No active plan to edit."
            return
        }
        guard let day = plan.days.first(where: { Calendar.current.isDate($0.date, inSameDayAs: target) }),
              let workout = day.generatedWorkout else {
            diff = nil
            resolutionNote = "That day doesn't have a generated workout to edit."
            return
        }
        resolutionNote = nil
        if let shown = diff, shown.before == workout { return }
        diff = WorkoutDiffBuilder.diff(for: proposal, workout: workout)
    }

    private func apply() {
        // Double-tap guard. MiniMemoryDiffCard documents why this is needed —
        // the captured `proposal` is a render-time snapshot that still reads
        // .pending on a second tap — but neither this card nor MiniPlanDiffCard
        // had it, so a fast double-tap fired the apply and the haptic
        // twice.
        guard !isApplying else { return }
        isApplying = true
        guard let applied = planStore.applyAccepted(proposal) else {
            isApplying = false
            resolve()
            return
        }
        diff = applied
        // If the user has already started this day's session, mirror the edit
        // into the live ActiveSession so they don't have to restart. A card for
        // another day edits that day's plan only.
        if let day = Self.isoDay.date(from: proposal.dateString) {
            sessionStore.applyWorkoutDiffToActiveSession(applied, forDay: day)
        }
        conv.setWorkoutProposalStatus(messageId: messageId, .applied)
        let haptic = UIImpactFeedbackGenerator(style: .medium)
        haptic.impactOccurred()
    }

    private func reject() {
        conv.setWorkoutProposalStatus(messageId: messageId, .rejected)
    }

    // MARK: - Display helpers

    private func short(_ ex: GeneratedExercise) -> String {
        "\(ex.name) · \(ex.sets)×\(ex.reps)"
    }

    private func rowEqual(_ a: GeneratedExercise, _ b: GeneratedExercise) -> Bool {
        a.name == b.name && a.sets == b.sets && a.reps == b.reps && a.restSeconds == b.restSeconds
    }
}
