// TodayScreen.swift — Phase 10 successor to StartScreen.
//
// Renders today's hero based on PlanStore.plan?.today(). DayKind drives the
// treatment:
//   - .lift / .mobility → workout-style hero (date, last-session card,
//     exercise preview from coach.db routine, "Start workout" CTA)
//   - .sport            → sport-day card; no exercise list. "Log session"
//     CTA opens SportLogSheet; once logged, the hero subtitle swaps to a
//     "45 min · hard" recap and the CTA hides. Tapping the recap re-opens
//     the sheet for edits.
//   - .rest             → rest card; encourages mobility
//   - .event            → event card
//   - no plan / pre-onboard → falls back to upper-1 hardcoded template
//     (so cold launches before onboarding completes still work; same path
//     UI tests use)
//
// Active sessions always win — if `store.active` exists we render its
// template regardless of today's plan, so the user can resume a workout
// even on a day the planner now thinks should be rest.

import SwiftUI

struct TodayScreen: View {
    @EnvironmentObject var store: SessionStore
    @EnvironmentObject var planStore: PlanStore
    @EnvironmentObject var memoryStore: MemoryStore
    @EnvironmentObject var tabSelection: TabSelectionStore
    @EnvironmentObject var customStore: CustomRoutineStore
    @EnvironmentObject var sportLogStore: SportLogStore
    @EnvironmentObject var activityDetection: ActivityDetectionStore
    @Environment(\.dynamicTypeSize) private var typeSize
    // Coach gate — same pair CoachBubble reads. The "personalized by coach"
    // badge must not render for users without consent/Pro, even when a stale
    // refinedByLLMAt stamp survives in the plan from before consent was
    // revoked (nothing clears the stamp on revocation).
    // Internal (not private) so the +Derived extension file can read them —
    // `insightCopy` gates the same way `isCoachPolished` does.
    @AppStorage(CoachConsent.storageKey) var consentGranted: Bool = false
    @AppStorage(CoachEntitlement.proKey) var proEntitled: Bool = false

    let onStart: () -> Void

    // Build 93 — inline editor on Today. The preview-sheet round trip
    // (tap card → open sheet → edit → close) felt indirect, so swap /
    // tap-to-edit / add / reorder all happen directly on Today's exercise
    // list now. `editableTemplate` is the in-flight, mutation-applied copy
    // of `template`; `didModify` flips true on any edit so the
    // "Save to library" pill knows when to surface.
    // editableTemplate / didModify / didSaveToLibrary / addingExercise /
    // actionSheetExIdx are internal (not private) so the editor extension in
    // TodayScreen+TemplateEditor.swift can read/write the same state the
    // body's onChange(of: template) guard protects.
    @State var editableTemplate: WorkoutTemplate?
    @State var didModify: Bool = false
    @State private var swappingExIdx: Int?
    @State private var editingExIdx: Int?
    @State var addingExercise: Bool = false
    @State private var inlineDetailExercise: Exercise?
    /// Build 102 — composite-tile migration. Tap on a Today exercise row now
    /// opens an action sheet instead of going straight to the editor; this
    /// drives that sheet. See ExerciseActionSheet + HANDOFF-tile-system.md §4a.
    @State var actionSheetExIdx: Int?
    /// Build 102 — action sheet's "Exercise history" row presents
    /// HistoryScreen filtered to a single exercise name.
    @State private var historyFilterExerciseName: String?
    @State var didSaveToLibrary: Bool = false
    /// Build 99 — pre-workout soreness check-in moved from an inline
    /// expand/collapse card to a header-adjacent pill that opens a modal sheet.
    /// "Train anyway" on a rest or event day. Without it those days rendered no
    /// exercise list and no CTA at all, and the only way to train was to leave
    /// Today, open the Week tab, tap into WeekDayEditSheet and drill down —
    /// four screens to say "actually, I want to lift".
    @State private var showTrainAnyway: Bool = false
    @State private var showingSportLog: Bool = false
    @State private var showingOffPlanSportLog: Bool = false
    /// Drives the read-only explanation sheet for the "personalized by coach"
    /// badge — shown only when today's generated workout was LLM-refined
    /// (`refinedByLLMAt` stamped). No accept / reject: the refinement is
    /// already applied; this is pure transparency.
    @State private var showCoachPolishedSheet: Bool = false
    /// Detected-activity confirm that landed on a day with a pending lift
    /// (confirmMode == .userChoice) — drives the keep-the-lift vs
    /// swap-for-the-sport dialog. Cancel leaves the banner up so the user
    /// can decide later.
    @State private var pendingDetectedChoice: DetectedActivity?

    // Derived read-only state (todayPlan, effectiveKind, template, hero copy,
    // …) lives in TodayScreen+Derived.swift; the inline editor surface +
    // template mutations live in TodayScreen+TemplateEditor.swift.

    // MARK: - Body

    private var header: some View {
        TabHeader(
            eyebrow: dateLabel,
            eyebrowTrailing: phaseEyebrow,
            title: heroTitle,
            subtitle: headerSubtitle,
            caption: heroCaption,
            // The title doubles as the workout switcher. Showcase
            // stops give almost every user something to switch to.
            wheel: TabHeader.WheelConfig(
                options: wheelOptions,
                selectedId: wheelSelection,
                onCommit: { commitWheel($0) },
                onSeeAll: { showTrainAnyway = true }
            )
        )
    }

    var body: some View {
        ZStack {
            Color.bg.ignoresSafeArea()

            VStack(spacing: 0) {
                // The header (eyebrow, card pager, pips, subtitle, season
                // line, coach note) scrolls with the list at every text size.
                // Pinned above the ScrollView it pushed the date row under
                // the status bar at AX5 (showcase 3.3), and at default size
                // with a season line it left the list about 24 pt above
                // Start (showcase 3.6).
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        header
                        // Detected-activity confirm card — "looks like you
                        // went skiing yesterday". One at a time; resolving
                        // promotes the next pending candidate. Transient by
                        // design (only when Health shows an outing we don't
                        // know about), so it coexists with the build-122
                        // one-decision rule below.
                        if let detected = activityDetection.pending.first {
                            DetectedActivityBanner(
                                activity: detected,
                                mode: detectedConfirmMode(detected),
                                onConfirm: { confirmDetectedActivity(detected) },
                                onDismiss: { activityDetection.markDismissed(detected) }
                            )
                            .padding(.horizontal, 20)
                            .padding(.top, 14)
                        }
                        // Build 122 — the mascot card, the season badge, the
                        // soreness prompt and the recovery readout used to sit
                        // here. Today answers one question (what am I doing,
                        // and where do I walk first), so anything that asked
                        // for a second decision came out. The soreness pill
                        // moved to Progress.
                        if effectiveKind == .rest {
                            // Rest day — Mr Kettle takes a stretch. A calm beat
                            // for a screen that has no session to start.
                            KettleView(pose: .stretch)
                                .frame(height: ScreenScale.scaled(132))
                                .frame(maxWidth: .infinity)
                                .padding(.top, 14)
                                .accessibilityHidden(true)
                        }
                        if effectiveKind == .sport, let sport = todayPlan?.sport {
                            // Mr Kettle does the user's actual sport — carve for
                            // snow, climb for climbing, pedal for MTB, else flex.
                            KettleView(pose: .forSport(sport.slug))
                                .frame(height: ScreenScale.scaled(132))
                                .frame(maxWidth: .infinity)
                                .padding(.top, 10)
                                .accessibilityHidden(true)
                        }
                        if effectiveKind == .sport, let note = todayPlan?.notes, !note.isEmpty {
                            sportPrescriptionCard(note)
                                .padding(.horizontal, 20)
                                .padding(.top, 14)
                        }
                        if effectiveKind.isWorkout {
                            if isCoachPolished {
                                coachPolishedBadge
                                    .padding(.horizontal, 20)
                                    .padding(.top, 10)
                            }
                            if let tmpl = editableTemplate {
                                inlineExerciseCard(tmpl)
                                    .padding(.horizontal, 20)
                                    .padding(.top, 14)
                                // didModify = unsaved edits ("Save changes"),
                                // didSaveToLibrary = just saved ("Saved" tick).
                                // Save success clears didModify, so the pill
                                // needs both to keep showing the confirmation.
                                if didModify || didSaveToLibrary {
                                    saveToLibraryPill
                                        .padding(.horizontal, 20)
                                        .padding(.top, 10)
                                }
                            }
                        }
                        if effectiveKind != .sport && store.active == nil {
                            offPlanSportLogRow
                                .padding(.horizontal, 20)
                                .padding(.top, 14)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 14)
                    if typeSize.isAccessibilitySize { scrolledSecondaryRows }
                }
                // The inset reserves exactly the bottom stack's height, so
                // the last row clears it at every Dynamic Type size.
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    bottomStack
                }
            }
        }
        .statusBarBackdrop()
        .foregroundStyle(Color.ink)
        .preferredColorScheme(.dark)
        .sheet(item: $editingExIdx.exerciseSheetItem) { wrapped in
            let ex = editableTemplate?.exercises[wrapped.index]
            let openedReps = ex.map { askedReps(for: $0) } ?? 8
            ExerciseEditorSheet(
                name: ex?.name ?? "Exercise",
                sets: ex?.targetSets ?? 3,
                reps: openedReps,
                rest: ex?.rest ?? 90,
                rpe: ex?.rpe,
                tempo: ex?.tempo,
                onSave: { sets, reps, rest in
                    updateExercise(at: wrapped.index, sets: sets, reps: reps, openedReps: openedReps, rest: rest)
                },
                onInfo: {
                    if let ex {
                        inlineDetailExercise = ExerciseLookupCache.shared.exercise(forName: ex.name)
                    }
                },
                onSwap: { swappingExIdx = wrapped.index }
            )
        }
        .sheet(item: $swappingExIdx.exerciseSheetItem) { wrapped in
            let originalName = editableTemplate?.exercises[wrapped.index].name ?? "exercise"
            let initial = similarFiltersForExercise(at: wrapped.index)
            ExercisePickerSheet(
                title: "Replace \(originalName)",
                initialFilters: initial,
                conversion: .swapIn,
                onPick: { picked in swapExercise(at: wrapped.index, with: picked) }
            )
        }
        .sheet(isPresented: $addingExercise) {
            ExercisePickerSheet(
                title: "Add exercise",
                conversion: .addToSession,
                onPick: { picked in appendExercise(picked) }
            )
        }
        .sheet(item: $inlineDetailExercise) { ex in
            ExerciseDetailSheet(
                exercise: ex, reason: todayPlan?.generatedWorkout?.slotReason(forExerciseId: ex.id))
        }
        .sheet(item: $actionSheetExIdx.exerciseSheetItem) { wrapped in
            let exerciseName = editableTemplate?.exercises[wrapped.index].name ?? "Exercise"
            let count = editableTemplate?.exercises.count ?? 0
            ExerciseActionSheet(
                exerciseName: exerciseName,
                onEdit: { editingExIdx = wrapped.index },
                onMoveUp: wrapped.index > 0 ? { moveExercise(at: wrapped.index, by: -1) } : nil,
                onMoveDown: wrapped.index < count - 1 ? { moveExercise(at: wrapped.index, by: 1) } : nil,
                onShowDetails: {
                    inlineDetailExercise = ExerciseLookupCache.shared.exercise(forName: exerciseName)
                },
                onShowHistory: { historyFilterExerciseName = exerciseName },
                onShowReplace: { swappingExIdx = wrapped.index },
                onDelete: { deleteExercise(at: wrapped.index) }
            )
        }
        .sheet(item: $historyFilterExerciseName.exerciseSheetItem) { wrapped in
            HistoryScreen(initialExerciseFilter: wrapped.name)
                .environmentObject(store)
        }
        .sheet(isPresented: $showCoachPolishedSheet) {
            CoachPolishedExplanationSheet(
                refinedAt: todayPlan?.generatedWorkout?.refinedByLLMAt,
                provenance: todayPlan?.generatedReason
            )
        }
        .sheet(isPresented: $showTrainAnyway) {
            // targetDate nil = start-now mode: pick or generate a workout and
            // begin the session immediately, same as the lift-day path.
            OverrideTodaySheet(onStartSession: onStart)
        }
        .sheet(isPresented: $showingSportLog) {
            // Guard inside the sheet builder rather than gating the modifier —
            // SwiftUI evaluates the builder only when isPresented goes true,
            // and the CTA wouldn't be visible without a sport in the first
            // place. The `?? Date()` is defensive: if the plan vanished
            // between tap and sheet build, we still render against today.
            if let sport = todayPlan?.sport {
                SportLogSheet(
                    date: Calendar.current.startOfDay(for: Date()),
                    sport: sport,
                    existing: todaySportLog,
                    onSave: { _, mins, intensity, note in
                        if var existing = todaySportLog {
                            existing.durationMinutes = mins
                            existing.intensity = intensity
                            existing.note = note
                            sportLogStore.update(existing)
                        } else {
                            sportLogStore.log(
                                sport: sport,
                                on: Date(),
                                durationMinutes: mins,
                                intensity: intensity,
                                note: note
                            )
                        }
                    }
                )
            }
        }
        .sheet(isPresented: $showingOffPlanSportLog) {
            if let first = offPlanSportChoices.first {
                SportLogSheet(
                    date: Calendar.current.startOfDay(for: Date()),
                    sport: todaySportLog?.sport ?? first,
                    existing: todaySportLog,
                    sportChoices: offPlanSportChoices,
                    onSave: { sport, mins, intensity, note in
                        if var existing = todaySportLog {
                            existing.sport = sport
                            existing.durationMinutes = mins
                            existing.intensity = intensity
                            existing.note = note
                            sportLogStore.update(existing)
                        } else {
                            sportLogStore.log(
                                sport: sport,
                                on: Date(),
                                durationMinutes: mins,
                                intensity: intensity,
                                note: note
                            )
                        }
                    }
                )
            }
        }
        .confirmationDialog(
            "Still planning to lift today?",
            isPresented: Binding(
                get: { pendingDetectedChoice != nil },
                set: { if !$0 { pendingDetectedChoice = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingDetectedChoice
        ) { activity in
            Button("Keep today's lift") {
                resolveDetectedActivity(activity, convertDay: false)
            }
            Button("Swap it for \(activity.activityLabel.lowercased())") {
                resolveDetectedActivity(activity, convertDay: true)
            }
            Button("Cancel", role: .cancel) { }
        } message: { activity in
            Text("Health shows \(activity.activityLabel.lowercased()) today. Keep your planned lift as-is and just log the session, or make today a sport day and rebalance the rest of the week.")
        }
        .onAppear {
            if editableTemplate == nil { editableTemplate = template }
        }
        .onChange(of: template) { _, newTemplate in
            // The underlying plan can change while Today stays on-screen — the
            // plan regenerates, a day override is scheduled, or an active
            // session appears/clears. Re-sync the editable copy so Start
            // consumes the current shape, unless the user hand-edited it (in
            // which case keep their edits rather than clobber them).
            if !didModify { editableTemplate = newTemplate }
        }
        .onReceive(StartWorkoutLaunch.shared.$pending) { pending in
            // StartWorkoutIntent (11c 7.1) asked to start. @Published emits
            // before the value lands, so take it on the next turn.
            guard pending else { return }
            Task { @MainActor in startFromIntentIfPending() }
        }
        .onChange(of: template != nil) { _, hasTemplate in
            // On a cold launch the template can arrive after the flag.
            if hasTemplate { startFromIntentIfPending() }
        }
    }

    /// Starts today's workout when the start intent's flag is up and there is
    /// one to start. A running workout is the shell's to take.
    private func startFromIntentIfPending() {
        guard StartWorkoutLaunch.shared.pending, store.active == nil, template != nil,
              StartWorkoutLaunch.shared.consume() else { return }
        startWorkout()
    }

    // MARK: - Detected-activity banner glue

    /// What confirming this outing does — see ActivityDetector.confirmMode
    /// for the rules. The interesting case: the outing is TODAY and today
    /// still has an un-trained planned lift, where whether to keep the
    /// lift or swap it for the sport is the user's call, so the confirm
    /// routes through a choice dialog instead of deciding for them.
    private func detectedConfirmMode(_ activity: DetectedActivity) -> DetectedActivityConfirmMode {
        let cal = Calendar.current
        // confirmMode only consults days inside the current training week,
        // so don't pay for start-of-day math over a multi-year session
        // history on every render the banner is visible for.
        let weekStart = Date().startOfTrainingWeek()
        let trainedDays = Set(
            store.savedSessions.lazy
                .filter { $0.startTime >= weekStart }
                .map { cal.startOfDay(for: $0.startTime) }
        )
        return ActivityDetector.confirmMode(
            for: activity,
            plan: planStore.plan,
            completedSessionDays: trainedDays
        )
    }

    private func confirmDetectedActivity(_ activity: DetectedActivity) {
        switch detectedConfirmMode(activity) {
        case .userChoice:
            pendingDetectedChoice = activity
        case .adjustWeek:
            resolveDetectedActivity(activity, convertDay: true)
        case .logOnly:
            resolveDetectedActivity(activity, convertDay: false)
        }
    }

    /// Terminal confirm path: retroactive sport log always; with
    /// `convertDay`, also persist a WeekEvent (intent, not output — it
    /// survives regens) and regenerate via updateOverrides so the planner
    /// re-lays the week: the day becomes a sport day, adjacent lifts
    /// lighten (defer-to-sport), and a hard outing counts toward the
    /// recent-hard-sport-days volume trim.
    private func resolveDetectedActivity(_ activity: DetectedActivity, convertDay: Bool) {
        // The user can log the day manually (SportLogSheet) while the
        // banner is up — pending only rebuilds on the next foreground
        // scan. Don't stack a second entry on a day that has one.
        if sportLogStore.entry(on: activity.day) == nil {
            sportLogStore.log(
                sport: activity.sport,
                on: activity.day,
                durationMinutes: activity.durationMinutes,
                intensity: activity.suggestedIntensity,
                note: "From Apple Health"
            )
        }
        if convertDay {
            planStore.updateOverrides(memory: memoryStore.memory) { overrides in
                // Planner takes the first event per date; don't stack a
                // second onto a day the user already booked something for.
                guard overrides.events(on: activity.day).isEmpty else { return }
                overrides.events.append(WeekEvent(
                    date: activity.day,
                    title: activity.activityLabel,
                    kind: .sportSession,
                    sport: activity.sport,
                    intensity: activity.suggestedIntensity
                ))
            }
        }
        activityDetection.markConfirmed(activity)
    }

    // MARK: - PR 8 — Missed-workout banner glue

    /// True when today's generated workout was LLM-polished in the background
    /// by the build-98 refinement pass. Drives the "personalized by coach"
    /// pill — purely informational; the change is already applied (refinement
    /// is the visible default for consented users, not a coach proposal).
    /// Entitlement-gated: a stamp left over from a consented refinement (or a
    /// pre-revocation manual swap via applyWorkoutDiff) must not surface coach
    /// UI once the coach is off.
    private var isCoachPolished: Bool {
        CoachEntitlement.unlocked(consent: consentGranted, pro: proEntitled)
            && todayPlan?.generatedWorkout?.refinedByLLMAt != nil
    }

    /// Non-blocking transparency pill: signals that the background LLM
    /// refinement reshaped today's exercise picks / intensity. Tapping opens
    /// a read-only explanation sheet — no Apply / Reject, since the change
    /// is already in the plan.
    private var coachPolishedBadge: some View {
        Button { showCoachPolishedSheet = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .scaledSystemFont(13, weight: .semibold)
                Text("PERSONALIZED BY COACH")
                    .styled(.micro)
                Spacer()
                Image(systemName: "info.circle")
                    .scaledSystemFont(11, weight: .semibold)
                    .foregroundStyle(Color.ink3)
            }
            .foregroundStyle(Color.accent)
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .background(Color.surface)
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.accentBorder, lineWidth: 0.5)
            )
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("today-coach-polished-badge")
        .accessibilityLabel("Personalized by coach. Tap for details.")
    }

    // MARK: - Buttons

    /// One primary action, then at most one secondary below it. Every
    /// secondary (Train anyway, Freestyle) uses `secondaryButton`.
    ///
    /// At accessibility text sizes only the primary action stays pinned.
    /// The Week route row and Freestyle wrap to two or three lines there,
    /// and pinned they left the list a band about 170 pt tall (AX5, iPhone
    /// 17 Pro), so they scroll at the end of the list instead.
    private var bottomStack: some View {
        VStack(spacing: 10) {
            primaryButton
            if !typeSize.isAccessibilitySize, showsFreestyle {
                freestyleButton
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .padding(.bottom, 24)
        // Opaque under the buttons, fading out above them, so rows that
        // scroll behind the stack never read through its text.
        .background(
            LinearGradient(
                stops: [
                    .init(color: Color.bg.opacity(0), location: 0),
                    .init(color: Color.bg, location: 0.25),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea(edges: .bottom)
        )
    }

    @ViewBuilder
    private var primaryButton: some View {
        switch effectiveKind {
        case .lift:
            VStack(spacing: 8) {
                workoutStartButton
                if !typeSize.isAccessibilitySize { weekRouteRow }
            }
        case .sport:
            // Only offer the log CTA when the day actually has a sport;
            // a bare sport day with no sport (rare — stale override) has
            // nothing to log against.
            if todayPlan?.sport != nil {
                sportLogButton
            } else {
                VStack(spacing: 8) {
                    Text("No sport set for today.")
                        .styled(.body)
                        .foregroundStyle(Color.ink3)
                    trainAnywayButton(id: "today-sport-missing-route")
                }
            }
        case .rest, .event:
            // Rest is the prescription, so this is deliberately secondary — but
            // it must exist. OverrideTodaySheet in start-now mode (targetDate
            // nil) already does exactly this job for the lift-day path.
            trainAnywayButton(id: "today-train-anyway")
        }
    }

    /// Rest and event days already offer "Train anyway", whose sheet
    /// carries Freestyle, so Freestyle shows on lift and sport days only.
    private var showsFreestyle: Bool {
        store.active == nil && effectiveKind != .rest && effectiveKind != .event
    }

    /// Why Start is disabled, or the no-plan prompt. Lift days only.
    @ViewBuilder
    private var weekRouteRow: some View {
        if let reason = startDisabledReason {
            routeToWeekRow(reason, id: "today-start-disabled-reason")
        } else if planStore.plan == nil {
            routeToWeekRow("No plan yet. Generate one on Week", id: "today-no-plan-route")
        }
    }

    /// The Week route row and Freestyle at the end of the list, used at
    /// accessibility sizes where only the primary action stays pinned.
    @ViewBuilder
    private var scrolledSecondaryRows: some View {
        let showsRoute = effectiveKind == .lift
            && (startDisabledReason != nil || planStore.plan == nil)
        if showsRoute || showsFreestyle {
            VStack(spacing: 10) {
                if showsRoute { weekRouteRow }
                if showsFreestyle { freestyleButton }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 14)
        }
    }

    /// Sports offered when logging a session the plan did not schedule:
    /// the user's sports with the primary first, else the catalog.
    private var offPlanSportChoices: [Sport] {
        let memory = memoryStore.memory
        var choices = memory.sports
        if let primary = memory.primarySport {
            choices.removeAll { $0 == primary }
            choices.insert(primary, at: 0)
        }
        if choices.isEmpty {
            choices = Sport.catalog.filter { $0.slug != "general-fitness" }
        }
        // A Health detection can log a sport the user never picked; the
        // picker needs a tag for the entry it is editing.
        if let logged = todaySportLog?.sport, !choices.contains(logged) {
            choices.insert(logged, at: 0)
        }
        return choices
    }

    private var offPlanSportLogRow: some View {
        let text = todaySportLog == nil ? "Log a sport day" : "Edit today's sport log"
        return Button {
            showingOffPlanSportLog = true
        } label: {
            Text(text)
                .font(.scaled("Inter-Regular", size: 13).weight(.semibold))
                .foregroundStyle(Color.accent)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("today-log-sport-off-plan")
        .accessibilityLabel(text)
        .accessibilityHint("Records a sport session for today without changing the plan")
    }

    private func routeToWeekRow(_ text: String, id: String) -> some View {
        Button {
            tabSelection.selected = .week
        } label: {
            Text(text)
                .font(.scaled("Inter-Regular", size: 13).weight(.semibold))
                .foregroundStyle(Color.accent)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
        .accessibilityLabel(text)
        .accessibilityHint("Opens the Week tab")
    }

    private func trainAnywayButton(id: String) -> some View {
        secondaryButton("Train anyway", id: id) { showTrainAnyway = true }
    }

    /// The one secondary style on Today: full width, outlined, under the
    /// primary action.
    private func secondaryButton(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.scaled("Inter-Regular", size: 13).weight(.bold))
                .foregroundStyle(Color.ink2)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.lineSoft, lineWidth: 1)
                )
                .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
        .accessibilityLabel(title)
    }

    /// Read-and-log prescription for a sport day — e.g. a coach-scheduled MTB
    /// ride's structure. Shown above the "Log session" CTA so the user reads
    /// the plan, does the session, then logs it. Populated from DayPlan.notes.
    private func sportPrescriptionCard(_ note: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "list.bullet")
                    .scaledSystemFont(13, weight: .semibold)
                    .foregroundStyle(Color.accent)
                Text((todayPlan?.sport?.name ?? "Sport").uppercased())
                    .styled(.micro)
                    .foregroundStyle(Color.accent)
            }
            Text(note)
                .font(.scaled("Inter-Regular", size: 14))
                .foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.surface)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.line, lineWidth: 0.5))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityIdentifier("today-sport-prescription")
        // Icon + uppercase sport name + the coach's note read as three
        // unrelated elements. One element, sport first.
        .accessibilityElement(children: .combine)
    }

    private var sportLogButton: some View {
        // Same visual treatment as the workout-start CTA — keeps the bottom
        // bar consistent across day kinds. Label flips to "Edit log" when
        // a log already exists for today so a re-tap clearly means edit.
        Button(action: { showingSportLog = true }) {
            HStack(spacing: 6) {
                Image(systemName: todaySportLog == nil ? "checkmark.circle" : "pencil.circle")
                    .scaledSystemFont(14, weight: .semibold)
                Text(todaySportLog == nil ? "Log session" : "Edit log")
                    .font(.scaled("SpaceGrotesk-SemiBold", size: 15))
            }
            .foregroundStyle(Color.accentInk)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(Color.accent)
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("today-log-sport")
    }

    /// Start an empty session and pick exercises as the gym allows. Shown on
    /// lift and sport days; rest and event days reach it through Train anyway.
    private var freestyleButton: some View {
        secondaryButton("Freestyle: build it as you go", id: "today-freestyle") {
            store.saveActive(store.createFreestyleSession())
            onStart()
        }
    }

    private var workoutStartButton: some View {
        Button(action: startWorkout) {
            HStack(spacing: 6) {
                Text(store.active == nil ? "Start workout" : "Resume workout")
                    .font(.scaled("SpaceGrotesk-SemiBold", size: 15))
                Image(systemName: "chevron.right")
                    .scaledSystemFont(14, weight: .semibold)
            }
            .foregroundStyle(Color.accentInk)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(Color.accent)
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .disabled(template == nil)
        .accessibilityIdentifier("today-start-workout")
        .accessibilityHint(startDisabledReason ?? "")
    }

    private func startWorkout() {
        // Use the inline-edited template if the user touched it; otherwise
        // fall back to the original computed template. Either way the
        // active session is created from what the user actually sees.
        if store.active == nil {
            if let tmpl = editableTemplate {
                store.saveActive(store.createSession(from: tmpl))
            } else if let tmpl = template {
                store.saveActive(store.createSession(from: tmpl))
            }
        }
        onStart()
    }
}

// MARK: - Preview

#Preview("Lift day with plan") {
    let suite = "TodayScreen.preview.lift"
    let defaults = UserDefaults(suiteName: suite)!
    defaults.removePersistentDomain(forName: suite)
    let plan = PlanStore(defaults: defaults)
    plan.setPlan(.sample())
    return TodayScreen(onStart: {})
        .environmentObject(SessionStore(defaults: defaults))
        .environmentObject(plan)
        .environmentObject(MemoryStore(defaults: defaults))
        .environmentObject(TabSelectionStore())
        .environmentObject(CustomRoutineStore(defaults: defaults))
        .environmentObject(SportLogStore(defaults: defaults))
        .environmentObject(ActivityDetectionStore(defaults: defaults))
}

#Preview("No plan (fallback)") {
    let suite = "TodayScreen.preview.fallback"
    let defaults = UserDefaults(suiteName: suite)!
    defaults.removePersistentDomain(forName: suite)
    return TodayScreen(onStart: {})
        .environmentObject(SessionStore(defaults: defaults))
        .environmentObject(PlanStore(defaults: defaults))
        .environmentObject(MemoryStore(defaults: defaults))
        .environmentObject(TabSelectionStore())
        .environmentObject(CustomRoutineStore(defaults: defaults))
        .environmentObject(SportLogStore(defaults: defaults))
        .environmentObject(ActivityDetectionStore(defaults: defaults))
}
