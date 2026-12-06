//
//  WorkoutCardPager.swift
//  PhaseTraining
//
//  Today's workout as a row of swipeable cards. Swiping left or right switches
//  which workout today runs, with a selection haptic on each change.
//
//  Bounded: the pager carries the planned session plus a few showcase, saved
//  and sample workouts. "See all" opens the existing OverrideTodaySheet, which
//  is also the accessible path (see below).
//
//  Accessibility: a horizontally scrolling row is a poor VoiceOver target, so
//  the pager exposes an .adjustable action (swipe up/down to move between
//  workouts) and a default action that opens the full sheet.
//

import SwiftUI
import UIKit

/// One stop on the pager.
struct WorkoutWheelOption: Identifiable, Equatable {
    /// `nil` routineId means the planned session — the generator's own choice.
    let id: String
    let title: String
    let subtitle: String?
    /// nil for the planned session; a CustomRoutine.id for a saved workout.
    let routineId: String?
    /// Non-nil for a SAMPLE stop: a generated session for the user's primary
    /// sport in this season, offered when the user has few or no saved
    /// workouts so a new install can feel what each phase's training is like
    /// without building anything. Not persisted as a routine.
    var sampleSeason: SeasonPhase? = nil
    /// Non-nil for a SHOWCASE stop: one of `ShowcaseRoutines.ids`, built by id
    /// rather than picked by the season selector. Not persisted as a routine.
    var showcaseRoutineId: Int? = nil
    /// Card fields. The goal tile's label ("Strength", "Muscle growth"), the
    /// session's estimated length, and the first five movement names.
    var goalLabel: String? = nil
    var minutes: Int? = nil
    var exerciseNames: [String] = []

    static let plannedId = "__planned__"
    static let samplePrefix = "sample:"
    static func sampleId(_ season: SeasonPhase) -> String { samplePrefix + season.rawValue }
    var isSample: Bool { sampleSeason != nil }

    static let showcasePrefix = "showcase:"
    static func showcaseId(_ routineId: Int) -> String { showcasePrefix + String(routineId) }
    var isShowcase: Bool { showcaseRoutineId != nil }

    /// Most movement names a card lists.
    static let cardExerciseLimit = 5

    static func showcase(routineId: Int, workout: GeneratedWorkout) -> WorkoutWheelOption {
        var option = WorkoutWheelOption(
            id: showcaseId(routineId),
            title: workout.title,
            subtitle: nil,
            routineId: nil,
            showcaseRoutineId: routineId,
            goalLabel: goalLabel(forRoutineId: routineId)
        )
        option.fillCard(from: workout)
        return option
    }

    /// The wheel's stop order: planned, showcase, saved, samples, cut at `cap`.
    /// Earlier groups win the slots, so samples only fill what the others leave.
    static func ordered(planned: WorkoutWheelOption, showcase: [WorkoutWheelOption],
                        saved: [WorkoutWheelOption], samples: [WorkoutWheelOption],
                        cap: Int) -> [WorkoutWheelOption] {
        Array(([planned] + showcase + saved + samples).prefix(cap))
    }

    /// A saved workout's stop. Minutes count each row the way the authored
    /// estimate does (3 sets when a row names none), floored at 15.
    static func saved(_ routine: CustomRoutine) -> WorkoutWheelOption {
        let ordered = routine.exercises.sorted { $0.position < $1.position }
        let seconds = ordered.reduce(0) {
            $0 + AuthoredRoutine.estimatedSeconds(sets: $1.sets ?? 3, reps: $1.reps ?? "")
        }
        return WorkoutWheelOption(
            id: routine.id,
            title: routine.name.isEmpty ? "Saved workout" : routine.name,
            subtitle: nil,
            routineId: routine.id,
            minutes: max(15, seconds / 60),
            exerciseNames: Array(ordered.map(\.name).prefix(cardExerciseLimit))
        )
    }

    /// The goal tile label for a coach.db routine.
    static func goalLabel(forRoutineId id: Int) -> String {
        WorkoutGoalTile.tile(forGoal: CoachDatabase.shared.routineGoal(id: id)).label
    }

    /// Minutes and the first movement names from a built session.
    mutating func fillCard(from workout: GeneratedWorkout) {
        minutes = workout.estimatedMinutes
        exerciseNames = Array(workout.exercises.map(\.name).prefix(Self.cardExerciseLimit))
    }

    /// A session's identity for the wheel: same title and same movement set is
    /// the same sample, whatever season produced it.
    static func sampleSignature(_ w: GeneratedWorkout) -> String {
        w.title + "|" + w.exercises.map(\.exerciseId).sorted().map(String.init).joined(separator: ",")
    }

    /// Keep only samples that are genuinely different sessions, in season
    /// order, and never one identical to the planned stop. A bodyweight user of
    /// a sport with one bodyweight routine was being shown five "seasons" that
    /// were all that routine; two seasons whose coach.db phase labels overlap
    /// resolve to the same authored routine even with a full gym. One honest
    /// stop beats five copies.
    static func distinctSamples(_ candidates: [(SeasonPhase, GeneratedWorkout)],
                                excluding planned: GeneratedWorkout?) -> [(SeasonPhase, GeneratedWorkout)] {
        var seen = Set<String>()
        if let planned { seen.insert(sampleSignature(planned)) }
        var out: [(SeasonPhase, GeneratedWorkout)] = []
        for (season, w) in candidates where !w.exercises.isEmpty {
            let sig = sampleSignature(w)
            if seen.insert(sig).inserted { out.append((season, w)) }
        }
        return out
    }
}

struct WorkoutCardPager: View {
    let options: [WorkoutWheelOption]
    /// Read-only. The pager does not own which workout is selected. That is
    /// derived from PlanStore's overrides, so it reports a change through
    /// `onCommit` and re-reads this on the next render.
    let selectedId: String
    /// Fired when the user settles on a different workout.
    let onCommit: (WorkoutWheelOption) -> Void
    /// Opens the full picker. Also the accessible path to everything the
    /// pager's cap leaves out.
    let onSeeAll: () -> Void

    @State private var scrolledId: String?
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Share of the screen the card takes. At accessibility text sizes the
    /// eyebrow, pips and subtitle grow too, and a 60% card pushed the date row
    /// above the status bar (AX5, iPhone 17 Pro, 2026-12-05).
    private var cardHeightFraction: CGFloat {
        typeSize.isAccessibilitySize ? 0.45 : 0.6
    }

    /// At accessibility sizes Today puts the header inside its vertical
    /// ScrollView, so the nearest container is that scroll view's viewport,
    /// which the bottom stack shrinks to a sliver at AX5. Size from the
    /// screen there instead.
    @ViewBuilder
    private func cardHeight(_ pager: some View) -> some View {
        if typeSize.isAccessibilitySize {
            pager.frame(height: UIScreen.main.bounds.height * cardHeightFraction)
        } else {
            // On the scroll view, outside the horizontal scroll, so the
            // container is the screen and not the scroll view itself.
            pager.containerRelativeFrame(.vertical) { h, _ in h * cardHeightFraction }
        }
    }

    private static let haptics = UISelectionFeedbackGenerator()

    private var selectedOption: WorkoutWheelOption? {
        options.first(where: { $0.id == selectedId })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            cardHeight(ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(options) { option in
                        card(option)
                            .containerRelativeFrame(.horizontal)
                            .id(option.id)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $scrolledId)
            .scrollDisabled(options.count <= 1))
            if options.count > 1 { pips }
        }
        .onAppear { scrolledId = selectedId }
        // Selection can also change from elsewhere (the See-all sheet writes
        // the same override), so follow it rather than fighting it.
        .onChange(of: selectedId) { _, new in
            if scrolledId != new { scrolledId = new }
        }
        .onChange(of: scrolledId) { _, new in
            guard let new, new != selectedId,
                  let option = options.first(where: { $0.id == new }) else { return }
            // Prepare-then-fire is what makes the pulse land with the snap
            // rather than a frame late.
            Self.haptics.prepare()
            Self.haptics.selectionChanged()
            onCommit(option)
        }
        // One element for VoiceOver, driven by swipe up/down rather than by
        // the horizontal scroll, which VoiceOver consumes for navigation.
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("today-workout-wheel")
        .accessibilityLabel("Today's workout")
        .accessibilityValue(accessibilityValueText)
        .accessibilityHint("Swipe up or down to switch workouts. Double tap to see all.")
        .accessibilityAdjustableAction { direction in
            guard let i = options.firstIndex(where: { $0.id == selectedId }) else { return }
            let next: Int
            switch direction {
            case .increment: next = min(i + 1, options.count - 1)
            case .decrement: next = max(i - 1, 0)
            @unknown default: return
            }
            guard next != i else { return }
            // Moving scrolledId is enough: the onChange above commits and
            // fires the haptic, so the two paths cannot diverge.
            scrolledId = options[next].id
        }
        .accessibilityAction { onSeeAll() }
    }

    private var accessibilityValueText: String {
        guard let option = selectedOption else { return "" }
        var parts = [option.title]
        if let goal = option.goalLabel { parts.append(goal) }
        if let minutes = option.minutes { parts.append("\(minutes) minutes") }
        return parts.joined(separator: ", ")
    }

    private func card(_ option: WorkoutWheelOption) -> some View {
        let selected = option.id == selectedId
        return VStack(alignment: .leading, spacing: 12) {
            Text(option.title)
                .styled(.displayL)
                .foregroundStyle(selected ? Color.ink : Color.ink3)
                .lineSpacing(-2)
                .lineLimit(2)
                .minimumScaleFactor(0.75)
                .fixedSize(horizontal: false, vertical: true)

            if option.goalLabel != nil || option.minutes != nil {
                HStack(spacing: 10) {
                    if let goal = option.goalLabel {
                        Text(goal.uppercased())
                            .styled(.micro)
                            .foregroundStyle(selected ? Color.accent : Color.ink3)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .overlay(
                                Capsule().strokeBorder(Color.line, lineWidth: 0.5)
                            )
                    }
                    if let minutes = option.minutes {
                        Text("\(minutes) MIN")
                            .styled(.micro)
                            .foregroundStyle(Color.ink3)
                    }
                }
            }

            // Names drop from the bottom when the card is too short for them.
            // The card height is fixed, so large Dynamic Type trades names for
            // room and never clips the title or the chip.
            ViewThatFits(in: .vertical) {
                ForEach((0...option.exerciseNames.count).reversed(), id: \.self) { count in
                    names(option, count: count, selected: selected)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.surface)
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.line, lineWidth: 0.5)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func names(_ option: WorkoutWheelOption, count: Int, selected: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(option.exerciseNames.prefix(count).enumerated()), id: \.offset) { _, name in
                Text(name)
                    .styled(.body)
                    .foregroundStyle(selected ? Color.ink2 : Color.ink3)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    /// Position, not a control. Tapping a pip would be a second hit target
    /// competing with the scroll for the same pixels.
    private var pips: some View {
        HStack(spacing: 5) {
            ForEach(options) { option in
                Capsule()
                    .fill(option.id == selectedId ? Color.accent : Color.line)
                    .frame(width: option.id == selectedId ? 14 : 5, height: 3)
                    .motion(.easeInOut(duration: 0.18), .movement, value: selectedId)
            }
            Button(action: onSeeAll) {
                Text("SEE ALL")
                    .styled(.micro)
                    .foregroundStyle(Color.ink3)
                    .padding(.leading, 8)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("today-wheel-see-all")
        }
        .accessibilityHidden(true)
    }
}
