// DayWorkoutPreviewSheet.swift — preview a planned day's workout with
// per-exercise editing + Start CTA when the day is today.
//
// Build 76: swap is enabled on EVERY day's preview (not just today), and
// the swap sheet is the full ExercisePickerSheet over coach.db's 789
// exercises with search + modality filter — not the narrower
// SubstituteExerciseSheet's curated 5-10 alternatives. Users can edit a
// future-day preview, save the result as a CustomRoutine for reuse, or
// start the workout immediately if it's today.
//
// Swaps mutate local @State `template`. Save-to-library persists as a
// CustomRoutine; Start (today only) consumes the in-flight template via
// SessionStore.createSession. Dismissing the sheet without either action
// discards the local swap — same shape as before, just unlocked for all
// days.

import SwiftUI

struct DayWorkoutPreviewSheet: View {
    let day: DayPlan
    /// `TrainingMemory.weeksInCurrentPhase`, for a routine day's reps by week.
    let planWeek: Int?
    /// Fires after Start to dismiss the host surface (WeekDayEditSheet, etc.)
    /// so the user lands directly in the active LogScreen.
    var onStartSession: (() -> Void)? = nil

    @EnvironmentObject private var sessionStore: SessionStore
    @EnvironmentObject private var customStore: CustomRoutineStore
    @EnvironmentObject private var memoryStore: MemoryStore
    @Environment(\.dismiss) private var dismiss

    @State private var template: WorkoutTemplate? = nil
    @State private var swappingExIdx: Int? = nil
    @State private var editingExIdx: Int? = nil
    @State private var addingExercise: Bool = false
    @State private var detailExercise: Exercise? = nil
    @State private var didSave: Bool = false
    /// Build 102 — composite-tile migration. Tap on a preview row now opens
    /// an action sheet (matching Today). The sheet still routes editor / swap
    /// / details via the existing state above; this just owns the open state.
    @State private var actionSheetExIdx: Int? = nil
    /// Build 102 — drives the filtered HistoryScreen presentation from the
    /// action sheet's "Exercise history" row.
    @State private var historyFilterExerciseName: String? = nil

    private var isToday: Bool {
        Calendar.current.isDateInToday(day.date)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.bg.ignoresSafeArea()
                if let template, !template.exercises.isEmpty {
                    content(template: template)
                } else {
                    emptyState
                }
                if template != nil {
                    VStack { Spacer(); bottomBar }
                }
            }
            .navigationTitle(headerLabel)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(Color.accent)
                }
            }
            .sheet(item: $swappingExIdx.exerciseSheetItem) { wrapped in
                let originalName = template?.exercises[wrapped.index].name ?? "exercise"
                // Pre-filter the picker to "similar exercises" — same muscle
                // bucket AND same movement category as the source. Falls
                // back to no filter if the source exercise can't be
                // resolved (custom routines without coach.db ids).
                let initial = similarFiltersForExercise(at: wrapped.index)
                ExercisePickerSheet(
                    title: "Replace \(originalName)",
                    initialFilters: initial,
                    conversion: .swapIn,
                    onPick: { picked in
                        swapExercise(at: wrapped.index, with: picked)
                    }
                )
            }
            .sheet(item: $editingExIdx.exerciseSheetItem) { wrapped in
                let ex = template?.exercises[wrapped.index]
                ExerciseEditorSheet(
                    name: ex?.name ?? "Exercise",
                    sets: ex?.targetSets ?? 3,
                    reps: ex?.targetReps ?? 8,
                    rest: ex?.rest ?? 90,
                    rpe: ex?.rpe,
                    tempo: ex?.tempo,
                    onSave: { sets, reps, rest in
                        updateExercise(at: wrapped.index, sets: sets, reps: reps, rest: rest)
                    },
                    onInfo: {
                        if let ex {
                            detailExercise = ExerciseLookupCache.shared.exercise(forName: ex.name)
                        }
                    },
                    onSwap: { swappingExIdx = wrapped.index }
                )
            }
            .sheet(isPresented: $addingExercise) {
                // No pre-filter — adding is open-ended, user might want a
                // finisher / accessory that isn't related to anything in
                // the current workout.
                ExercisePickerSheet(
                    title: "Add exercise",
                    conversion: .addToSession,
                    onPick: { picked in appendExercise(picked) }
                )
            }
            .sheet(item: $detailExercise) { ex in
                ExerciseDetailSheet(exercise: ex)
            }
            .sheet(item: $actionSheetExIdx.exerciseSheetItem) { wrapped in
                let exercises = template?.exercises ?? []
                let exerciseName = exercises.indices.contains(wrapped.index)
                    ? exercises[wrapped.index].name : "Exercise"
                let nextIdx = SupersetEditing.nextIndex(
                    exercises, after: wrapped.index, groupOf: { $0.supersetGroup })
                let inSuperset = exercises.indices.contains(wrapped.index)
                    && exercises[wrapped.index].supersetGroup != nil
                ExerciseActionSheet(
                    exerciseName: exerciseName,
                    onEdit: { editingExIdx = wrapped.index },
                    onShowDetails: {
                        detailExercise = ExerciseLookupCache.shared.exercise(forName: exerciseName)
                    },
                    onShowHistory: { historyFilterExerciseName = exerciseName },
                    onShowReplace: { swappingExIdx = wrapped.index },
                    supersetNextName: nextIdx.map { exercises[$0].name },
                    onSupersetWithNext: nextIdx == nil ? nil : { supersetWithNext(at: wrapped.index) },
                    onRemoveFromSuperset: inSuperset ? { removeFromSuperset(at: wrapped.index) } : nil,
                    onDelete: { deleteExercise(at: wrapped.index) }
                )
            }
            .sheet(item: $historyFilterExerciseName.exerciseSheetItem) { wrapped in
                HistoryScreen(initialExerciseFilter: wrapped.name)
                    .environmentObject(sessionStore)
            }
        }
        .presentationBackground(Color.bg)
        .preferredColorScheme(.dark)
        .onAppear {
            if template == nil { template = day.workoutTemplate(planWeek: planWeek) }
        }
    }

    // MARK: - Pieces

    private var headerLabel: String {
        isToday ? "Today's workout" : weekdayLabel
    }

    private var weekdayLabel: String {
        let f = DateFormatter()
        f.dateFormat = "EEE MMM d"
        return f.string(from: day.date)
    }

    /// Build 90: switched from VStack→ScrollView to List so the exercise
    /// rows get drag-to-reorder via .onMove + .editMode(.active) — same
    /// pattern as CustomRoutineEditSheet. listStyle(.insetGrouped) gives
    /// the section-card look that mirrors the previous surface treatment.
    private func content(template: WorkoutTemplate) -> some View {
        List {
            Section {
                header(template: template)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 12, trailing: 0))
            }

            Section {
                let grouped = SupersetGrouping.layout(template.exercises) { $0.supersetGroup }
                ForEach(Array(grouped.enumerated()), id: \.offset) { idx, gi in
                    previewExerciseTile(
                        gi.element,
                        position: idx + 1,
                        grouping: gi
                    )
                    .listRowBackground(Color.surface)
                    .listRowSeparatorTint(Color.lineSoft)
                }
                .onMove(perform: moveExercises)
                addExerciseRow
                    .listRowBackground(Color.surface)
                    .listRowSeparator(.hidden)
            }

            if !isToday {
                Section {
                    Text("Edits stay local. Tap Save to library to keep them.")
                        .font(.monoXS)
                        .foregroundStyle(Color.ink3)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            }

            // Spacer section so the last row clears the sticky bottom bar.
            Section {
                Color.clear.frame(height: 90)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        }
        .scrollContentBackground(.hidden)
        .listStyle(.insetGrouped)
        .environment(\.editMode, .constant(.active))
    }

    /// SwiftUI .onMove handler — reorder the in-flight template's exercises.
    ///
    /// .onMove fires in RENDER-order indices, but `template.exercises` is in
    /// source order (which is what coach.db / saveToLibrary persist). Since
    /// `previewExerciseTile` already iterates a superset-grouped view, the
    /// render order has group members adjacent — applying the move to that
    /// grouped view then writing the result back to source preserves group
    /// adjacency for free.
    private func moveExercises(from source: IndexSet, to dest: Int) {
        guard let tmpl = template else { return }
        let grouped = SupersetGrouping.layout(tmpl.exercises) { $0.supersetGroup }
        var renderOrder = grouped.map { $0.element }
        renderOrder.move(fromOffsets: source, toOffset: dest)
        template = WorkoutTemplate(
            id: tmpl.id,
            name: tmpl.name,
            category: tmpl.category,
            exercises: renderOrder
        )
    }

    private func header(template: WorkoutTemplate) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(template.name.uppercased())
                .styled(.micro)
                .foregroundStyle(Color.accent)
            Text(summaryLine(template))
                .font(.scaled("Inter-Regular", size: 13))
                .foregroundStyle(Color.ink2)
            if let credit = day.routineSourceCredit {
                RoutineSourceCreditLine(credit: credit)
            }
        }
    }

    private func summaryLine(_ t: WorkoutTemplate) -> String {
        let movements = t.exercises.count == 1 ? "1 movement" : "\(t.exercises.count) movements"
        if let mins = day.durationMinutes {
            return "\(movements) · ~\(mins) min"
        }
        if let mins = day.generatedWorkout?.estimatedMinutes {
            return "\(movements) · ~\(mins) min"
        }
        return movements
    }

    /// HANDOFF §4a: identical shape to TodayScreen — `.composite` leading
    /// (56pt photo + 28pt muscle chip) + `.overflow` trailing + `.presentation`
    /// density. Whole row + ••• button open ExerciseActionSheet, which is
    /// where edit / details / history / swap / delete now live.
    ///
    /// `grouping` carries the superset label + first/last hints so the row
    /// can prefix "A1"/"A2"/… to the title and draw the accent left band.
    /// Sheet dispatch uses `grouping.originalIndex` (NOT the rendered
    /// position) so mutations still hit the right `template.exercises` slot
    /// even when supersets re-order the visual list.
    private func previewExerciseTile(
        _ ex: ExerciseTemplate,
        position: Int,
        grouping: SupersetGroupedItem<ExerciseTemplate>
    ) -> some View {
        let displayName: String = {
            if let label = grouping.label { return "\(label)  \(ex.name)" }
            return ex.name
        }()
        let inSuperset = grouping.groupSize >= 2
        let bucket = ExerciseLookupCache.shared.bucket(forName: ex.name) ?? .chest
        let photoURL = ExerciseLookupCache.shared.thumbnailURL(forName: ex.name)
        let exerciseID = ExerciseLookupCache.shared.exerciseID(forName: ex.name)
        let originalIdx = grouping.originalIndex
        return ExerciseTile(
            vm: .init(
                leading: .composite(exerciseID: exerciseID, photoURL: photoURL, group: bucket, side: bucket.naturalSide),
                title: displayName,
                meta: "\(ex.targetSets) sets · \(ex.targetReps) reps · rest \(ex.rest)s",
                trailing: .overflow(onTap: { actionSheetExIdx = originalIdx }),
                onTap: { actionSheetExIdx = originalIdx }
            ),
            density: .presentation
        )
        .overlay(alignment: .leading) {
            if inSuperset {
                let topRadius: CGFloat = grouping.isFirstInGroup ? 1.5 : 0
                let bottomRadius: CGFloat = grouping.isLastInGroup ? 1.5 : 0
                UnevenRoundedRectangle(
                    topLeadingRadius: topRadius,
                    bottomLeadingRadius: bottomRadius,
                    bottomTrailingRadius: bottomRadius,
                    topTrailingRadius: topRadius,
                    style: .continuous
                )
                .fill(Color.accent)
                .frame(width: 3)
                .padding(.top, grouping.isFirstInGroup ? 4 : -2)
                .padding(.bottom, grouping.isLastInGroup ? 4 : -2)
                .accessibilityHidden(true)
            }
        }
        .accessibilityIdentifier("preview-edit-\(position)")
    }

    /// Remove the exercise at `idx` from the in-flight template. Wired to
    /// the action sheet's destructive "Delete from workout" row.
    private func deleteExercise(at idx: Int) {
        guard let tmpl = template, tmpl.exercises.indices.contains(idx) else { return }
        var remaining = tmpl.exercises
        remaining.remove(at: idx)
        template = WorkoutTemplate(
            id: tmpl.id,
            name: tmpl.name,
            category: tmpl.category,
            exercises: remaining
        )
    }

    /// Pair the exercise at `idx` with the row drawn after it. The group
    /// rides the template into `SessionStore.createSession`, so the pair
    /// starts in Log as A1 and A2.
    private func supersetWithNext(at idx: Int) {
        guard let tmpl = template else { return }
        var exercises = tmpl.exercises
        guard SupersetEditing.pairWithNext(&exercises, at: idx, group: \.supersetGroup) else { return }
        template = WorkoutTemplate(id: tmpl.id, name: tmpl.name,
                                   category: tmpl.category, exercises: exercises)
    }

    private func removeFromSuperset(at idx: Int) {
        guard let tmpl = template else { return }
        var exercises = tmpl.exercises
        SupersetEditing.remove(&exercises, at: idx, group: \.supersetGroup)
        template = WorkoutTemplate(id: tmpl.id, name: tmpl.name,
                                   category: tmpl.category, exercises: exercises)
    }

    /// Trailing row inside the exercise card — opens the picker with no
    /// pre-filter and appends the picked exercise to the template.
    private var addExerciseRow: some View {
        Button {
            addingExercise = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "plus.circle")
                    .scaledSystemFont(15, weight: .medium, within: 18)
                    .foregroundStyle(Color.accent)
                    .frame(width: 18, alignment: .leading)
                Text("Add exercise")
                    .font(.scaled("Inter-Regular", size: 14))
                    .foregroundStyle(Color.accent)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("preview-add-exercise")
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "calendar.badge.exclamationmark")
                .scaledSystemFont(26)
                .foregroundStyle(Color.ink3)
            Text("No workout planned")
                .styled(.body)
                .foregroundStyle(Color.ink2)
            Text("This day doesn't have a lift or mobility session.")
                .font(.monoXS)
                .foregroundStyle(Color.ink3)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
    }

    /// Sticky bottom bar. Save is always present once a template is loaded;
    /// Start workout is added only when the day is today (other days don't
    /// have a session to begin yet — the planner regenerates on the day-of).
    private var bottomBar: some View {
        HStack(spacing: 10) {
            Button(action: saveToLibrary) {
                HStack(spacing: 6) {
                    Image(systemName: didSave ? "checkmark" : "tray.and.arrow.down")
                        .scaledSystemFont(13, weight: .semibold)
                    Text(didSave ? "Saved" : "Save to library")
                        .font(.scaled("SpaceGrotesk-SemiBold", size: 14))
                }
                .foregroundStyle(didSave ? Color.ok : Color.ink)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Color.surface)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.line, lineWidth: 0.5))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .disabled(didSave)
            .accessibilityIdentifier("preview-save-to-library")

            if isToday {
                Button(action: start) {
                    Text("Start workout")
                        .font(.scaled("SpaceGrotesk-SemiBold", size: 15))
                        .foregroundStyle(Color.accentInk)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Color.accent)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 24)
    }

    // MARK: - Swap filters + mutation

    /// Resolve "similar exercises" filters for the picker when swapping.
    /// Index → name resolution lives here; the bucket + category lookup is
    /// the shared ExerciseFilters.similar(toExerciseNamed:) all three swap
    /// surfaces use.
    private func similarFiltersForExercise(at idx: Int) -> ExerciseFilters {
        guard let tmpl = template, tmpl.exercises.indices.contains(idx) else { return ExerciseFilters() }
        return .similar(toExerciseNamed: tmpl.exercises[idx].name)
    }

    /// Append a new exercise to the end of the in-flight template. Uses
    /// the picked exercise's defaults (sets/reps/rest) when available, with
    /// reasonable fallbacks (3×8, 90s rest) when coach.db doesn't have a
    /// prescription stored. Same shape as swapExercise so the saved-to-
    /// library path keeps working.
    private func appendExercise(_ picked: Exercise) {
        guard let tmpl = template else { return }
        let newEx = ExerciseTemplate(
            id: "added-\(UUID().uuidString)",
            name: picked.name,
            type: picked.modality,
            unit: "lbs",
            targetSets: picked.defaultSets ?? 3,
            targetReps: Self.parseRepsLeading(picked.defaultReps) ?? 8,
            rest: AuthoredRoutine.parseRest(picked.defaultRest) ?? 90
        )
        template = WorkoutTemplate(
            id: tmpl.id,
            name: tmpl.name,
            category: tmpl.category,
            exercises: tmpl.exercises + [newEx]
        )
        memoryStore.recordAdd(name: picked.name)
    }

    /// Update sets/reps/rest on an in-place exercise (no swap). Preserves
    /// id + name + type + rpe + tempo so the saved-to-library + prev-session
    /// lookup paths keep working.
    private func updateExercise(at idx: Int, sets: Int, reps: Int, rest: Int) {
        guard let tmpl = template, tmpl.exercises.indices.contains(idx) else { return }
        let old = tmpl.exercises[idx]
        var newExercises = tmpl.exercises
        newExercises[idx] = ExerciseTemplate(
            id: old.id,
            name: old.name,
            type: old.type,
            unit: old.unit,
            targetSets: sets,
            targetReps: reps,
            rest: rest,
            rpe: old.rpe,
            tempo: old.tempo,
            supersetGroup: old.supersetGroup
        )
        template = WorkoutTemplate(
            id: tmpl.id,
            name: tmpl.name,
            category: tmpl.category,
            exercises: newExercises
        )
    }

    private func swapExercise(at idx: Int, with picked: Exercise) {
        guard let tmpl = template, tmpl.exercises.indices.contains(idx) else { return }
        let old = tmpl.exercises[idx]
        var newExercises = tmpl.exercises
        newExercises[idx] = ExerciseTemplate(
            id: old.id,
            name: picked.name,
            type: picked.modality,
            unit: old.unit,
            targetSets: picked.defaultSets ?? old.targetSets,
            targetReps: Self.parseRepsLeading(picked.defaultReps) ?? old.targetReps,
            rest: AuthoredRoutine.parseRest(picked.defaultRest) ?? old.rest,
            supersetGroup: old.supersetGroup
        )
        template = WorkoutTemplate(
            id: tmpl.id,
            name: tmpl.name,
            category: tmpl.category,
            exercises: newExercises
        )
        // Same preference record as the Today editor's swap.
        memoryStore.recordSwap(out: old.name, in: picked.name)
    }

    private func start() {
        guard let template else { return }
        sessionStore.saveActive(sessionStore.createSession(from: template))
        dismiss()
        onStartSession?()
    }

    /// Snapshot the current (possibly swap-mutated) template as a CustomRoutine
    /// in the user's library. Doesn't dismiss — flips the button into a
    /// "Saved" affordance so the user can still hit Start without re-opening
    /// the sheet.
    private func saveToLibrary() {
        guard let template, !template.exercises.isEmpty else { return }
        let routine = CustomRoutine(
            id: UUID().uuidString,
            name: template.name,
            exercises: template.exercises.enumerated().map { idx, ex in
                CustomRoutineExercise(
                    id: UUID().uuidString,
                    exerciseId: ExerciseNameLookup.anyId(ex.name) ?? 0,
                    name: ex.name,
                    position: idx + 1,
                    sets: ex.targetSets,
                    reps: String(ex.targetReps),
                    rest: "\(ex.rest)s",
                    notes: nil,
                    supersetGroup: ex.supersetGroup
                )
            },
            createdAt: Date()
        )
        customStore.save(routine)
        didSave = true
        let haptic = UINotificationFeedbackGenerator()
        haptic.notificationOccurred(.success)
    }

    private static func parseRepsLeading(_ s: String?) -> Int? {
        guard let s else { return nil }
        let digits = s.prefix(while: { $0.isNumber })
        return Int(digits)
    }
}

/// A coach.db routine's source credit, printed verbatim (11c 6.6). Shared by
/// the day preview and Complete.
struct RoutineSourceCreditLine: View {
    let credit: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("SOURCE")
                .styled(.micro)
                .foregroundStyle(Color.ink3)
            Text(credit)
                .font(.monoXS)
                .foregroundStyle(Color.ink3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Source: \(credit)")
        .accessibilityIdentifier("routine-source-credit")
    }
}
