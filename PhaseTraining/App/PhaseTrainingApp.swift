import SwiftUI
import StoreKit
import TipKit

@main
struct PhaseTrainingApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(CoachConsent.storageKey) private var coachConsentGranted: Bool = false

    @StateObject private var session: SessionStore
    @StateObject private var memory: MemoryStore
    @StateObject private var plan: PlanStore
    @StateObject private var custom  = CustomRoutineStore()
    @StateObject private var recentPicks = RecentPicksStore()
    @StateObject private var tabSelection = TabSelectionStore()
    @StateObject private var conv = CoachConversationStore()
    @StateObject private var sportLog = SportLogStore()
    @StateObject private var subscriptions = SubscriptionStore()
    @StateObject private var activityDetection = ActivityDetectionStore()
    @State private var watchSync: WatchSyncCoordinator?
    @State private var todayWidget: TodayWidgetPublisher?

    /// UI tests pass `--ui-test-onboarded` to skip the first-launch onboarding cover
    /// without persisting state to UserDefaults.
    private let uiTestSkipsOnboarding = ProcessInfo.processInfo.arguments.contains("--ui-test-onboarded")

    /// Asks for an App Store review after the third completed week, once per
    /// app version. Skipped in UI-test launches.
    private func promptForReviewIfEarned() {
        guard !uiTestSkipsOnboarding, memory.isOnboarded else { return }
        let policy = ReviewPromptPolicy()
        let version = FeedbackMail.currentAppVersion
        let weeks = ReviewPromptPolicy.completedWeeks(snapshots: plan.pastPlans,
                                                      sessions: session.savedSessions)
        guard policy.shouldPrompt(completedWeeks: weeks, appVersion: version),
              let scene = UIApplication.shared.connectedScenes
                .first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene
        else { return }
        AppStore.requestReview(in: scene)
        policy.markPrompted(appVersion: version)
    }

    #if DEBUG
    /// DEBUG-only: when `--regenerate-muscle-chips` is passed, present the
    /// MuscleChipGeneratorView on launch with `autoRunOnAppear: true` so a
    /// single simctl launch + ~5s pause completes the entire generation
    /// cycle. Pair with `--ui-test-onboarded` to skip the welcome gate.
    @State private var autoRegenerateChips: Bool = ProcessInfo.processInfo.arguments.contains("--regenerate-muscle-chips")
    #endif

    /// UI tests pass `--ui-test-reset` to start from a clean slate. Routes
    /// through `MemoryStore.wipeAllUserData()` (UserDefaults + SQLite) on launch
    /// so it matches the production "Erase all my data" path exactly.
    init() {
        // Before any view: a Live Activity button can launch the app in the background.
        RestActivityButtonActions.install()
        MetricKitSubscriber.shared.start()
        try? Tips.configure()
        if ProcessInfo.processInfo.arguments.contains("--ui-test-reset") {
            // Same canonical wipe the production "Erase all my data" action
            // uses, so the two can't drift. Unlike the old inline key list,
            // this also clears the SQLite store — a hand-kept list missed it,
            // so UI tests could inherit saved sessions/routines from a prior run.
            MemoryStore.wipeAllUserData()
        }
        // UITest seeds, DEBUG-only so they can't ship in a release binary and
        // overwrite a real user's plan:
        //   --seed-supersets-demo → a 5-exercise active session with two
        //     supersets (A1/A2, B1/B2) plus a solo, so the live LogScreen shows
        //     the band + A1/A2/B1/B2 label rendering at runtime. Writes the REAL
        //     `pt_active_session` key in `.standard` (not a separate suite —
        //     LogScreen reads SessionStore, which only looks there), so it must
        //     stay inside this DEBUG block. Pair with --ui-test-reset.
        //   --seed-plan-demo  → TODAY is a lift day with a 5-exercise
        //     generatedWorkout (TodayScreen resolves the planned-user branch,
        //     not the upper-1 fallback) — the start→log→save path.
        //   --seed-sport-demo → TODAY is a SPORT day (today-log-sport CTA) —
        //     the log-a-sport-session path.
        // Both pair with --ui-test-onboarded + --ui-test-reset; the latter
        // clears pt_week_plan first so the seed lands last. Auto-regen is gated
        // on memory.onboardedAt (nil under reset), so the seed isn't clobbered.
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--seed-supersets-demo") {
            Self.seedSupersetsDemo()
        }
        //   --seed-hang-demo → an active hangboard session: a max hang ("8s hold")
        //     and repeaters ("6 hangs (7s on / 3s off)"), for the hold timer.
        if ProcessInfo.processInfo.arguments.contains("--seed-hang-demo") {
            Self.seedHangDemo()
        }
        if ProcessInfo.processInfo.arguments.contains("--seed-plan-demo") {
            Self.seedPlanDemo()
        }
        //   --seed-one-lift-day → the plan-demo workout today and rest for the
        //     six days after, so a rebuild makes today the first of one lift.
        //     With --seed-ski-primary that is a ski day, which trains quads.
        if ProcessInfo.processInfo.arguments.contains("--seed-one-lift-day") {
            Self.seedPlanDemo(liftDays: 1)
        }
        if ProcessInfo.processInfo.arguments.contains("--seed-sport-demo") {
            Self.seedSportDemo()
        }
        //   --seed-arc-deload → this week's overrides carry arcDeload = applied,
        //     so the Week tab shows the arc deload notice and Today reads
        //     DELOAD. Pairs with --seed-plan-demo.
        if ProcessInfo.processInfo.arguments.contains("--seed-arc-deload") {
            Self.seedArcDeload()
        }
        //   --seed-saved-workouts → three CustomRoutines, so Today's title
        //     wheel has somewhere to scroll TO. Without saved workouts the
        //     wheel has one stop and is deliberately not rendered, so this is
        //     required to exercise it at all. Pair with --seed-plan-demo.
        if ProcessInfo.processInfo.arguments.contains("--seed-saved-workouts") {
            Self.seedSavedWorkouts()
        }
        //   --seed-imported-history → three recent imported Back Squat
        //     workouts (100 kg x 5) and no native history, so a Back Squat row
        //     shows the proven-strength "from history" suggestion. Pair with
        //     --seed-supersets-demo.
        if ProcessInfo.processInfo.arguments.contains("--seed-imported-history") {
            Self.seedImportedHistory()
        }
        //   --seed-history-typo → the same three imported Back Squat workouts
        //     at 225 lb x 5, one with a 900 lb typo set, so History check
        //     lists it and the suggestion stays near 225.
        if ProcessInfo.processInfo.arguments.contains("--seed-history-typo") {
            Self.seedImportedHistory(typo: true)
        }
        //   --seed-unmatched-import → with --seed-imported-history: three sets
        //     under a name the catalog can't match, so Health & Imports offers
        //     "1 name didn't match" and the Unmatched names sheet.
        if ProcessInfo.processInfo.arguments.contains("--seed-unmatched-import") {
            Self.seedUnmatchedImport()
        }
        //   --seed-rep-gap → with --seed-supersets-demo: Back Squat was 185 x 10
        //     last time (saved natively) and today asks for 5 reps, so the pill
        //     remaps proven strength to 5 reps instead of adding 5 lb.
        //   --seed-snow-sport-demo → TODAY is a SNOWBOARDING sport day, so the
        //     sport-matched Kettle loop (KettlePose.forSport) shows him carving.
        if ProcessInfo.processInfo.arguments.contains("--seed-snow-sport-demo") {
            Self.seedSnowSportDemo()
        }
        //   --seed-rest-day-demo → TODAY is a REST day, so the stretch Kettle shows.
        if ProcessInfo.processInfo.arguments.contains("--seed-rest-day-demo") {
            Self.seedRestDayDemo()
        }
        //   --seed-missed-drop-demo → a PAST missed push day in a
        //     week-full plan (4 lifts → reshuffle drop-rule fires), with
        //     focus-tagged future lifts, so the autopilot drops the miss on
        //     launch and the weekly check-in lists it read-only.
        if ProcessInfo.processInfo.arguments.contains("--seed-missed-drop-demo") {
            Self.seedMissedDropDemo()
        }
        //   --seed-missed-move-demo → a PAST missed push day in a 3-lift week
        //     whose only valid rest target is +2, so the autopilot moves it on
        //     launch and Week shows the reason line and the Undo button.
        if ProcessInfo.processInfo.arguments.contains("--seed-missed-move-demo") {
            Self.seedMissedMoveDemo()
        }
        //   --seed-support-demo → ski-primary + climbing-support (Tue medium,
        //     Sat big) with a plan that has climbing .sport days on those
        //     weekdays, so the Week tab renders the SupportBadge. Pair with
        //     --ui-test-onboarded --ui-test-reset.
        if ProcessInfo.processInfo.arguments.contains("--seed-support-demo") {
            Self.seedSupportDemo()
        }
        //   --seed-ski-primary → ski-primary, no support pattern; the Profile
        //     "Support sport" row appears and its editor opens empty.
        if ProcessInfo.processInfo.arguments.contains("--seed-ski-primary") {
            Self.seedSkiPrimary()
        }
        //   --seed-ski-season → ski-primary plus one alpine ski day in the
        //     sport log two days ago, so Progress shows SKI SEASON at 1 day
        //     and the empty SKI READINESS card.
        if ProcessInfo.processInfo.arguments.contains("--seed-ski-season") {
            Self.seedSkiSeason()
        }
        //   --seed-climber → climbing-primary memory with a body weight and two
        //     max-hang tests, so Progress shows the finger-strength card.
        if ProcessInfo.processInfo.arguments.contains("--seed-climber") {
            Self.seedClimber()
        }
        //   --seed-season-countdown → the already-seeded primary sport goes
        //     to pre-season with a season opener 34 days out, so Today's
        //     eyebrow reads "<SPORT> · PRE-SEASON" and its subtitle ends
        //     "season in 34d". Pair with --seed-ski-primary (or any seed
        //     that writes a primary sport) and --seed-plan-demo.
        if ProcessInfo.processInfo.arguments.contains("--seed-season-countdown") {
            Self.seedSeasonCountdown()
        }
        //   --seed-progress-demo → seven saved sessions, one 100 days back and six across five weeks, with
        //     progressing weights, plus a body-weight and a body-composition
        //     log, so every card on the Progress tab has real data. Progress
        //     gates PER CARD, so a seed that populates only sessions would
        //     leave the body cards hidden and a smoke test blind to them.
        if ProcessInfo.processInfo.arguments.contains("--seed-progress-demo") {
            Self.seedProgressDemo()
        }
        //   --seed-belief-demo → pairs with --seed-progress-demo and runs after it:
        //     an as-planned outcome for each of the six recent sessions and one
        //     bench test result, so every section of the belief page has data.
        if ProcessInfo.processInfo.arguments.contains("--seed-belief-demo") {
            Self.seedBeliefDemo()
        }
        //   --seed-feedback-demo → pairs with --seed-progress-demo and runs after
        //     it: two feedback entries, one with hurt areas and a long note. Its
        //     own flag because hurt areas change muscle recovery.
        if ProcessInfo.processInfo.arguments.contains("--seed-feedback-demo") {
            Self.seedFeedbackDemo()
        }
        //   --seed-past-weeks-demo → pairs with --seed-progress-demo and runs
        //     after it: eight past week plans and five weekly check-ins, for the
        //     Planned / Done and Weekly Check-ins cards.
        if ProcessInfo.processInfo.arguments.contains("--seed-past-weeks-demo") {
            Self.seedPastWeeksDemo()
        }
        //   --seed-body-only-demo → body-weight + body-composition logs and
        //     NO saved sessions. Progress gates per card rather than per tab
        //     precisely for this user; the whole screen used to collapse to
        //     "Nothing yet." and hide data they had actually entered.
        if ProcessInfo.processInfo.arguments.contains("--seed-body-only-demo") {
            Self.seedBodyOnlyDemo()
        }
        #endif
        // Upsize URLCache so coach.db image bytes survive across app launches.
        // The catalog serves ~555 images from raw.githubusercontent.com; the
        // default 4 MB memory + 20 MB disk evicts them almost immediately.
        URLCache.shared = URLCache(
            memoryCapacity: 32 * 1024 * 1024,
            diskCapacity: 256 * 1024 * 1024
        )
        WeeklyReminderScheduler.registerDelegate()
        // After the wipe and seeds, so the store reads what they wrote. A Siri
        // intent or Live Activity button can launch the app in the background,
        // and the registry needs the store to rebuild the running workout.
        let sessionStore = SessionStore()
        _session = StateObject(wrappedValue: sessionStore)
        ActiveWorkoutRegistry.shared.store = sessionStore
        // Same reason: the body-weight intent writes through the live store.
        let memoryStore = MemoryStore()
        _memory = StateObject(wrappedValue: memoryStore)
        BodyWeightIntentActions.store = memoryStore
        // Same reason: the start intent names the workout from the live plan.
        let planStore = PlanStore()
        _plan = StateObject(wrappedValue: planStore)
        StartWorkoutLaunch.planStore = planStore
    }

    #if DEBUG
    /// Debug-only: write a 5-exercise supersetted ActiveSession into
    /// UserDefaults so the live LogScreen shows the band + A1/A2/B1/B2
    /// labels. Mirrors the encoder config in SessionStore so the on-disk
    /// shape matches. Pair with `--ui-test-onboarded` to skip the welcome
    /// gate so the active-session bar surfaces immediately on launch.
    ///
    /// Writes the REAL `pt_active_session` key in `.standard` — SessionStore
    /// reads only there, so a separate suite would make the seed invisible.
    /// That is exactly why this is DEBUG-gated: in a release binary it would
    /// overwrite a user's in-flight workout.
    /// --seed-rep-gap: last Back Squat session was 185 x 10, today asks for 5.
    private static var repGapSquatSets: [LoggedSet] {
        guard ProcessInfo.processInfo.arguments.contains("--seed-rep-gap") else { return [] }
        return (1...3).map { LoggedSet(num: $0, weight: "185", reps: "10", rpe: "", done: true) }
    }

    private static func seedHangDemo() {
        func hang(_ id: String, _ name: String, sets: Int, reps: Int, label: String) -> LoggedExercise {
            LoggedExercise(id: id, name: name, type: nil, unit: LoggedExercise.bodyweightUnit,
                           targetSets: sets, targetReps: reps, rest: 120,
                           sets: (1...sets).map { LoggedSet(num: $0, weight: "", reps: "\(reps)", rpe: "", done: false) },
                           prevSets: [], repsLabel: label)
        }
        let session = ActiveSession(
            templateId: "demo-hang", name: "Fingers", category: "Demo",
            startTime: Date().addingTimeInterval(-5 * 60),
            exercises: [
                hang("maxhang", "Hangboard Max Hang (20mm Edge)", sets: 5, reps: 8, label: "8s hold"),
                hang("repeaters", "Hangboard Repeaters (7/3 Protocol)", sets: 3, reps: 6, label: "6 hangs (7s on / 3s off)"),
            ],
            feel: nil, note: nil)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        if let data = PersistenceLog.attempt("PhaseTrainingApp encode", .plan, { try encoder.encode(session) }) {
            UserDefaults.standard.set(data, forKey: "pt_active_session")
        }
    }

    private static func seedSupersetsDemo() {
        if !repGapSquatSets.isEmpty {
            // The same session saved natively, so the history profile has
            // an estimate (185 x 10 -> e1RM 246.7) to remap to 5 reps.
            let start = Date().addingTimeInterval(-3 * 86_400)
            _ = UserDatabase.shared.saveSession(SavedSession(
                templateId: "seed-rep-gap", name: "Legs", category: "lift", startTime: start,
                exercises: [LoggedExercise(id: "squat", name: "Back Squat", type: "Barbell", unit: "lbs",
                                           targetSets: 3, targetReps: 10, rest: 180,
                                           sets: repGapSquatSets, prevSets: [])],
                feel: nil, note: nil, endTime: start.addingTimeInterval(3000), duration: 3000))
        }
        let session = ActiveSession(
            templateId: "demo-supersets",
            name: "Upper · superset demo",
            category: "Demo",
            startTime: Date().addingTimeInterval(-12 * 60),
            exercises: [
                LoggedExercise(
                    id: "bench", name: "Bench Press", type: "Barbell", unit: "lbs",
                    targetSets: 3, targetReps: 8, rest: 90,
                    sets: [
                        LoggedSet(num: 1, weight: "135", reps: "8", rpe: "7", done: true),
                        LoggedSet(num: 2, weight: "135", reps: "8", rpe: "", done: false),
                        LoggedSet(num: 3, weight: "135", reps: "8", rpe: "", done: false),
                    ],
                    prevSets: [],
                    supersetGroup: 1
                ),
                LoggedExercise(
                    id: "row", name: "DB Row", type: "Dumbbell", unit: "lbs",
                    targetSets: 3, targetReps: 10, rest: 90,
                    sets: [
                        LoggedSet(num: 1, weight: "55", reps: "10", rpe: "7", done: true),
                        LoggedSet(num: 2, weight: "55", reps: "10", rpe: "", done: false),
                        LoggedSet(num: 3, weight: "55", reps: "10", rpe: "", done: false),
                    ],
                    prevSets: [],
                    supersetGroup: 1
                ),
                LoggedExercise(
                    id: "squat", name: "Back Squat", type: "Barbell", unit: "lbs",
                    targetSets: 3, targetReps: 5, rest: 180,
                    sets: [
                        LoggedSet(num: 1, weight: "225", reps: "5", rpe: "8", done: false),
                        LoggedSet(num: 2, weight: "225", reps: "5", rpe: "", done: false),
                        LoggedSet(num: 3, weight: "225", reps: "5", rpe: "", done: false),
                    ],
                    prevSets: repGapSquatSets,
                    supersetGroup: nil
                ),
                LoggedExercise(
                    id: "curl", name: "Cable Curl", type: "Cable", unit: "lbs",
                    targetSets: 3, targetReps: 12, rest: 60,
                    sets: [
                        LoggedSet(num: 1, weight: "40", reps: "12", rpe: "", done: false),
                        LoggedSet(num: 2, weight: "40", reps: "12", rpe: "", done: false),
                        LoggedSet(num: 3, weight: "40", reps: "12", rpe: "", done: false),
                    ],
                    prevSets: [],
                    supersetGroup: 2
                ),
                LoggedExercise(
                    id: "pushdown", name: "Tricep Pushdown", type: "Cable", unit: "lbs",
                    targetSets: 3, targetReps: 12, rest: 60,
                    sets: [
                        LoggedSet(num: 1, weight: "50", reps: "12", rpe: "", done: false),
                        LoggedSet(num: 2, weight: "50", reps: "12", rpe: "", done: false),
                        LoggedSet(num: 3, weight: "50", reps: "12", rpe: "", done: false),
                    ],
                    prevSets: [],
                    supersetGroup: 2
                ),
            ],
            feel: nil,
            note: nil
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        if let data = PersistenceLog.attempt("PhaseTrainingApp encode", .plan, { try encoder.encode(session) }) {
            UserDefaults.standard.set(data, forKey: "pt_active_session")
        }
    }

    /// --seed-arc-deload: the current week's overrides with the arc deload applied.
    private static func seedArcDeload() {
        var overrides = WeekOverrides(weekStart: Date().startOfTrainingWeek())
        overrides.arcDeload = .applied
        if let data = PersistenceLog.attempt("PhaseTrainingApp encode", .plan, { try PlanStore.encoder().encode(overrides) }) {
            UserDefaults.standard.set(data, forKey: PlanStore.overridesKey)
        }
    }

    /// UITest-only: write a deterministic 7-day WeekPlan to `pt_week_plan` where
    /// `day(date)` builds each day, encoded with `.secondsSince1970` to match
    /// `PlanStore.decoder()`. Shared by the --seed-*-demo hooks.
    ///
    /// EVERY day is built by `day(_:)` (same kind), not just today, so a midnight
    /// rollover between `init()` (which stamps these dates) and the first Today
    /// render (which re-resolves "today" via `startOfDay(now)`) can't land
    /// "today" on a different day kind and make the seeded CTA vanish.
    ///
    /// Safe against clobber: PlanStore's auto-regen is gated on
    /// `memory.onboardedAt` (nil under --ui-test-reset), and --ui-test-reset
    /// clears `pt_week_plan` in `init()` before this runs.
    private static func seedWeekPlan(day: (Date) -> DayPlan) {
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        let days: [DayPlan] = (0..<7).map { i in
            day(cal.date(byAdding: .day, value: i, to: start) ?? start)
        }
        let plan = WeekPlan(days: days, generatedAt: Date(), inputsHash: "ui-test-seed")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        if let data = PersistenceLog.attempt("PhaseTrainingApp encode", .plan, { try encoder.encode(plan) }) {
            UserDefaults.standard.set(data, forKey: "pt_week_plan")
        }
    }

    /// --seed-plan-demo: TODAY is a lift day carrying a 5-exercise
    /// generatedWorkout, so TodayScreen resolves the planned-user branch rather
    /// than the upper-1 fallback (which only fires when `planStore.plan == nil`).
    /// --seed-saved-workouts: three saved routines for the Today card pager.
    /// Real exercise ids so the rows resolve photos and muscle buckets like
    /// any other workout.
    private static func seedSavedWorkouts() {
        let store = CustomRoutineStore()
        let specs: [(String, [(Int, String)])] = [
            ("Quick Push",  [(900, "Bench Press"), (904, "Overhead Press"), (953, "Tricep Pushdown")]),
            ("Pull Day",    [(922, "Pull Up"), (1028, "Incline Row"), (546, "Lateral Raise")]),
            ("Legs, Short", [(544, "Skullcrusher"), (24, "Face Pull")]),
        ]
        for (offset, spec) in specs.enumerated() {
            let exercises = spec.1.enumerated().map { i, ex in
                CustomRoutineExercise(id: UUID().uuidString, exerciseId: ex.0, name: ex.1,
                                      position: i, sets: 3, reps: "8", rest: "90", notes: nil)
            }
            store.save(CustomRoutine(id: "seed-routine-\(offset)",
                                     name: spec.0,
                                     exercises: exercises,
                                     createdAt: Date().addingTimeInterval(Double(-offset) * 60)))
        }
    }

    private static func seedPlanDemo(liftDays: Int = 7) {
        let workout = GeneratedWorkout(
            title: "Push day",
            summary: "5 movements · ~50 min",
            exercises: [
                GeneratedExercise(id: "seed-1", exerciseId: 1, name: "Bench Press",
                                  pattern: "horizontal-press", isCompound: true,
                                  sets: 4, reps: "5", restSeconds: 150, rpe: "8"),
                GeneratedExercise(id: "seed-2", exerciseId: 2, name: "Overhead Press",
                                  pattern: "vertical-press", isCompound: true,
                                  sets: 3, reps: "8", restSeconds: 120, rpe: "8"),
                GeneratedExercise(id: "seed-3", exerciseId: 3, name: "Incline DB Press",
                                  pattern: "horizontal-press", isCompound: true,
                                  sets: 3, reps: "10", restSeconds: 90),
                GeneratedExercise(id: "seed-4", exerciseId: 4, name: "Lateral Raise",
                                  pattern: "lateral-raise", isCompound: false,
                                  sets: 3, reps: "15", restSeconds: 60),
                GeneratedExercise(id: "seed-5", exerciseId: 5, name: "Tricep Pushdown",
                                  pattern: "elbow-extension", isCompound: false,
                                  sets: 3, reps: "12", restSeconds: 60),
            ],
            estimatedMinutes: 50,
            provenance: "UITest seed · push/pull/legs day 1"
        )
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        seedWeekPlan { date in
            let offset = cal.dateComponents([.day], from: today, to: date).day ?? 0
            guard offset < liftDays else { return DayPlan(date: date, kind: .rest, title: "Rest") }
            return DayPlan(date: date, kind: .lift, title: "Push day",
                           generatedWorkout: workout, generatedReason: "UITest seed")
        }
    }

    /// --seed-sport-demo: TODAY is a `.sport` day with a Sport attached, so
    /// TodayScreen renders the `today-log-sport` CTA. SportLogSheet defaults to
    /// 60 min / moderate, so the minimal log path is open + save (2 taps).
    private static func seedSportDemo() {
        guard let sport = Sport.catalog.first(where: { $0.slug == "climbing" })
                ?? Sport.catalog.first else { return }
        seedWeekPlan { date in
            DayPlan(date: date, kind: .sport, title: sport.name,
                    sport: sport, generatedReason: "UITest seed")
        }
    }

    private static func seedSnowSportDemo() {
        guard let sport = Sport.catalog.first(where: { $0.slug == "snowboarding" })
                ?? Sport.catalog.first else { return }
        seedWeekPlan { date in
            DayPlan(date: date, kind: .sport, title: sport.name,
                    sport: sport, generatedReason: "UITest seed")
        }
    }

    private static func seedRestDayDemo() {
        seedWeekPlan { date in
            DayPlan(date: date, kind: .rest, title: "Rest", generatedReason: "UITest seed")
        }
    }

    /// UITest-only: a ski-primary TrainingMemory (off-season), the base for the
    /// support seeds. Shared so the Profile-row gate (ski/snow primary) is met.
    private static func seedClimber() {
        guard let climb = Sport.catalog.first(where: { $0.slug == "climbing" }) else { return }
        var m = TrainingMemory()
        m.sports = [climb]
        m.primarySport = climb
        m.seasonsBySport = [climb: .preSeason]
        m.defaultSeason = .preSeason
        m.experience = .intermediate
        m.equipment = [.fullGym]
        m.weightKg = 70
        let now = Date()
        m.maxHangTests = [
            MaxHangTest(date: now.addingTimeInterval(-42 * 86_400), addedKg: 15, bodyKg: 70),
            MaxHangTest(date: now.addingTimeInterval(-7 * 86_400), addedKg: 20, bodyKg: 70),
        ]
        writeSeedMemory(m)
    }

    private static func skiPrimaryMemory() -> TrainingMemory? {
        guard let ski = Sport.catalog.first(where: { $0.slug == "alpine-skiing" }) else { return nil }
        var m = TrainingMemory()
        m.sports = [ski]
        m.primarySport = ski
        m.seasonsBySport = [ski: .offSeason]
        m.defaultSeason = .offSeason
        m.experience = .intermediate
        m.equipment = [.fullGym]
        m.liftDaysPerWeek = 3
        m.age = 33   // → redditFitness derived era, so the era step has a row
        return m
    }

    /// Write memory directly (key + encoder mirror MemoryStore), leaving
    /// `onboardedAt` nil so PlanStore's auto-regen stays gated off.
    /// The memory an earlier seed wrote, else a fresh one.
    private static func seededMemory() -> TrainingMemory {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .secondsSince1970
        return UserDefaults.standard.data(forKey: "pt_training_memory")
            .flatMap { try? dec.decode(TrainingMemory.self, from: $0) } ?? TrainingMemory()
    }

    /// --seed-season-countdown: see the launch-arg comment. Reads whatever
    /// memory an earlier seed wrote so the sport is not duplicated here.
    private static func seedSeasonCountdown() {
        var m = seededMemory()
        if let sport = m.primarySport {
            m.seasonsBySport[sport] = .preSeason
        } else {
            m.defaultSeason = .preSeason
        }
        let cal = Calendar.current
        m.peakDate = cal.date(byAdding: .day, value: 34, to: cal.startOfDay(for: Date()))
        writeSeedMemory(m)
    }

    private static func writeSeedMemory(_ m: TrainingMemory) {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .secondsSince1970
        if let data = PersistenceLog.attempt("PhaseTrainingApp encode", .plan, { try enc.encode(m) }) {
            UserDefaults.standard.set(data, forKey: "pt_training_memory")
        }
    }

    /// --seed-imported-history / --seed-history-typo: imported sets only, no
    /// native session. The typo variant logs 225 lb and puts one 900 lb set
    /// in the most recent workout.
    private static func seedImportedHistory(typo: Bool = false) {
        guard let squat = CoachDatabase.shared.exerciseId(forImportName: "Back Squat") else { return }
        let now = Date()
        let rows = (1...3).flatMap { week -> [ImportedSet] in
            let at = now.addingTimeInterval(-Double(week) * 4 * 86_400)
            return (1...3).map { n in
                let kg = typo
                    ? (week == 1 && n == 3 ? 900 : 225) * ImportUnitCorrection.kgPerLb
                    : 100
                return ImportedSet(id: ImportedSet.makeId(source: .fitbodCSV, performedAt: at,
                                                          exerciseNameRaw: "Back Squat", setNum: n),
                                   source: .fitbodCSV, exerciseId: squat, exerciseNameRaw: "Back Squat",
                                   performedAt: at, setNum: n, weight: kg, reps: 5, rir: nil, rpe: nil)
            }
        }
        UserDatabase.shared.insertImportedSets(rows)
    }

    /// --seed-unmatched-import: imported sets the catalog can't resolve.
    private static func seedUnmatchedImport() {
        let at = Date().addingTimeInterval(-6 * 86_400)
        let name = "Zercher Hold Thing"
        UserDatabase.shared.insertImportedSets((1...3).map { n in
            ImportedSet(id: ImportedSet.makeId(source: .fitbodCSV, performedAt: at, exerciseNameRaw: name, setNum: n),
                        source: .fitbodCSV, exerciseId: nil, exerciseNameRaw: name,
                        performedAt: at, setNum: n, weight: 60, reps: 8, rir: nil, rpe: nil)
        })
    }

    /// --seed-progress-demo: a populated Progress tab. Keeps the memory an
    /// earlier seed wrote (a primary sport from --seed-ski-primary).
    ///
    /// Writes seven saved sessions (one 100 days back, six across the last five weeks) with progressing
    /// weights (so sessions/wk, volume/wk, top exercises, PR feed and recent
    /// sessions all have content), a bodyweight so the strength-ratios card
    /// un-hides, and body-weight + body-composition logs so those two cards
    /// render as well.
    ///
    /// Sessions go in through the LEGACY `pt_sessions` UserDefaults key
    /// rather than UserDatabase directly: SessionStore.init imports that blob
    /// into user.db on first launch, and --ui-test-reset (which wipes both
    /// stores) clears the migration flag, so the import runs. That reuses the
    /// shipped path instead of a second write path that could drift from it.
    ///
    /// Exercise names resolve in coach.db so the muscle-balance and
    /// strength-ratio cards aren't empty.
    private static func seedProgressDemo() {
        let sessions = seedProgressSessions()

        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .secondsSince1970
        if let data = PersistenceLog.attempt("PhaseTrainingApp encode", .plan, { try enc.encode(sessions) }) {
            UserDefaults.standard.set(data, forKey: "pt_sessions")
            // Belt and braces: --ui-test-reset already clears this, but a run
            // without it would otherwise skip the import and show an empty tab.
            UserDefaults.standard.removeObject(forKey: "pt_sessions_migrated_v1")
        }

        var memory = seededMemory()
        memory.liftDaysPerWeek = 3
        memory.gender = .male
        memory.weightKg = BodyMetrics.lbToKg(180)
        memory.bodyWeightLog = seedBodyWeightLog()
        memory.bodyCompositionLog = seedBodyCompositionLog()
        writeSeedMemory(memory)
    }

    /// The seven sessions behind `seedProgressDemo`. Dated off one clock fixed
    /// for the process, so `seedBeliefDemo` rebuilds the same ids.
    private static let seedProgressClock = Date()

    private static func seedProgressSessions() -> [SavedSession] {
        let cal = Calendar.current
        let now = seedProgressClock

        // (days back, bench, squat) — monotonically increasing so every
        // session after the first lands PRs.
        let progression: [(Int, Int, Int)] = [
            // One session past the strength card's 90-day self-delta window,
            // so the card has a prior best to show the change against.
            (100, 125, 185),
            (32, 135, 205),
            (24, 145, 215),
            (16, 155, 225),
            (10, 165, 235),
            (4,  175, 245),
            (1,  185, 255),
        ]

        // Mood after: the oldest session is unrated, one reads "same", the
        // rest "better", so Progress renders "5 of your last 6 left you
        // feeling better".
        let moods: [String?] = [nil, "better", "better", "same", "better", "better", "better"]
        return progression.enumerated().map { idx, entry in
            let (daysBack, bench, squat) = entry
            let start = cal.date(byAdding: .day, value: -daysBack, to: now) ?? now
            return SavedSession(
                templateId: "seed-progress",
                name: "Upper + Lower",
                category: "Full body",
                startTime: start,
                exercises: [
                    seedLoggedExercise(name: "Barbell Bench Press", weight: bench, reps: 5, sets: 3),
                    seedLoggedExercise(name: "Barbell Back Squat", weight: squat, reps: 5, sets: 3),
                ],
                feel: "Right", note: nil, mood: moods[idx],
                endTime: start.addingTimeInterval(3300), duration: 3300
            )
        }
    }

    /// --seed-belief-demo: outcomes and one test result for the belief page.
    /// Pairs with --seed-progress-demo and runs after it. Writes an as-planned
    /// lift outcome for each of the six sessions inside the 90-day window
    /// (the 100-day one is outside it) and a bench test result on the 175 lb
    /// session, four days back, with the prediction a few lb under the e1RM.
    private static func seedBeliefDemo() {
        let cal = Calendar.current
        let recent = seedProgressSessions().suffix(6)
        let outcomes = recent.map { session in
            DayOutcome(
                sessionId: session.id,
                date: cal.startOfDay(for: session.startTime),
                kind: .asPlanned,
                plannedDayKind: .lift,
                plannedTitle: session.name,
                plannedExercises: session.exercises.map(\.name),
                plannedWorkingSets: 6,
                plannedMinutes: nil,
                targetMinutes: nil,
                loggedTemplateId: session.templateId,
                loggedTitle: session.name,
                loggedExercises: session.exercises.map(\.name),
                completedWorkingSets: 6,
                durationMinutes: 55,
                swaps: [], dropped: [], added: [],
                recordedAt: session.endTime
            )
        }
        if let data = PersistenceLog.attempt("PhaseTrainingApp encode", .plan, { try PlanStore.encoder().encode(outcomes) }) {
            UserDefaults.standard.set(data, forKey: PlanStore.dayOutcomesKey)
        }

        guard let test = recent.first(where: { $0.exercises.first?.sets.first?.weight == "175" }) else { return }
        let e1RM = StrengthStandards.epley1RM(weight: 175, reps: 5)
        UserModelStore(defaults: .standard).testResults = [
            TestResult(lift: .bench, date: test.startTime, weight: 175, reps: 5,
                       e1RM: e1RM, sessionId: test.id, predicted: e1RM - 6)
        ]
    }

    /// --seed-feedback-demo: entries for the Recent Feedback card. The newest
    /// has every row part, with a note too long for two lines.
    private static func seedFeedbackDemo() {
        var memory = seededMemory()
        memory.feedback = [
            FeedbackEntry(date: seedProgressClock.addingTimeInterval(-4 * 86400), difficulty: "right"),
            FeedbackEntry(date: seedProgressClock.addingTimeInterval(-86400), difficulty: "too_hard",
                          hurtAreas: ["lower back", "shoulder"],
                          notes: "Shoulder ached on the last two bench sets and my lower back was tight coming out of the bottom of every squat"),
        ]
        writeSeedMemory(memory)
    }

    /// --seed-past-weeks-demo: the last eight weeks as plan snapshots (one all
    /// rest) and five check-ins. The newest check-in has every row part, the
    /// second only a rating, the third only its week. Check-in dates are set:
    /// at the largest text size "WEEK OF DEC 7" fits one line and "WEEK OF
    /// DEC 14" takes two, so the four rows the card lists all have two digits.
    private static func seedPastWeeksDemo() {
        let cal = Calendar.current
        let thisWeek = seedProgressClock.startOfTrainingWeek(calendar: cal)
        func week(_ back: Int) -> Date {
            cal.date(byAdding: .day, value: -7 * back, to: thisWeek) ?? thisWeek
        }
        let snapshots = (1...8).map { back -> WeekPlanSnapshot in
            let start = week(back)
            let liftDays = back == 6 ? 0 : 1 + back % 4
            let days = (0..<7).map { i in
                DayPlan(date: cal.date(byAdding: .day, value: i, to: start) ?? start,
                        kind: i < liftDays ? .lift : .rest,
                        title: i < liftDays ? "Full body" : "Rest")
            }
            return WeekPlanSnapshot(weekStart: start,
                                    plan: WeekPlan(days: days, generatedAt: start, inputsHash: "ui-test-seed"),
                                    actualSessionIDs: [], capturedAt: start)
        }
        if let data = PersistenceLog.attempt("PhaseTrainingApp encode", .plan, { try PlanStore.encoder().encode(snapshots) }) {
            UserDefaults.standard.set(data, forKey: PlanStore.pastPlansKey)
        }

        var memory = seededMemory()
        func monday(_ day: Int) -> Date {
            cal.date(from: DateComponents(year: 2026, month: 11, day: day)) ?? thisWeek
        }
        memory.weeklyCheckIns = [
            WeeklyCheckIn(weekStart: monday(2), intent: "Deload", lastWeekRating: "too_hard"),
            WeeklyCheckIn(weekStart: monday(9), intent: "More volume", lastWeekRating: "right"),
            WeeklyCheckIn(weekStart: monday(16)),
            WeeklyCheckIn(weekStart: monday(23), lastWeekRating: "too_hard"),
            WeeklyCheckIn(weekStart: monday(30), intent: "Less volume before the climbing trip",
                          lastWeekRating: "too_easy",
                          notes: "Squats moved well. Pressing after climbing did not."),
        ]
        writeSeedMemory(memory)
    }

    /// --seed-body-only-demo: the body logs from `seedProgressDemo` with no
    /// saved sessions, so the Progress tab must render its body cards rather
    /// than the empty state.
    private static func seedBodyOnlyDemo() {
        var memory = TrainingMemory()
        memory.liftDaysPerWeek = 3
        memory.bodyWeightLog = seedBodyWeightLog()
        memory.bodyCompositionLog = seedBodyCompositionLog()
        writeSeedMemory(memory)
    }

    private static func seedBodyWeightLog() -> [BodyWeightEntry] {
        let cal = Calendar.current
        let now = Date()
        return [
            BodyWeightEntry(date: cal.date(byAdding: .day, value: -30, to: now) ?? now, weightKg: 82.0),
            BodyWeightEntry(date: cal.date(byAdding: .day, value: -16, to: now) ?? now, weightKg: 81.4),
            BodyWeightEntry(date: cal.date(byAdding: .day, value: -2, to: now) ?? now, weightKg: 81.6),
        ]
    }

    private static func seedBodyCompositionLog() -> [BodyCompositionEntry] {
        let cal = Calendar.current
        let now = Date()
        return [
            BodyCompositionEntry(date: cal.date(byAdding: .day, value: -30, to: now) ?? now,
                                 bodyFatPercent: 19.4, leanMassKg: 66.1, method: "DEXA"),
            // Newest reading carries lean only — the card's latest-non-nil
            // rule must still surface the BF stat above its sparkline.
            BodyCompositionEntry(date: cal.date(byAdding: .day, value: -2, to: now) ?? now,
                                 leanMassKg: 66.9, method: "InBody"),
        ]
    }

    private static func seedLoggedExercise(name: String,
                                           weight: Int,
                                           reps: Int,
                                           sets: Int) -> LoggedExercise {
        LoggedExercise(
            id: name, name: name, type: "Barbell", unit: "lbs",
            targetSets: sets, targetReps: reps, rest: 120,
            sets: (1...sets).map { i in
                LoggedSet(num: i, weight: "\(weight)", reps: "\(reps)",
                          rpe: "8", done: true)
            },
            prevSets: []
        )
    }

    /// --seed-ski-primary: ski-primary memory with NO support pattern, so the
    /// Profile "Support sport" row appears (gated to ski/snow) and its editor
    /// opens empty. Used by the editor UI test.
    private static func seedSkiPrimary() {
        guard let m = skiPrimaryMemory() else { return }
        writeSeedMemory(m)
    }

    private static func seedSkiSeason() {
        guard let m = skiPrimaryMemory(), let ski = m.primarySport else { return }
        writeSeedMemory(m)
        SportLogStore().log(sport: ski, on: Date().addingTimeInterval(-2 * 86_400),
                            durationMinutes: 240, intensity: .hard)
    }

    /// --seed-support-demo: ski-primary + a climbing support pattern (Tue
    /// medium, Sat big) + a plan whose Tue/Sat are climbing `.sport` days, so
    /// the Week tab renders the SupportBadge.
    private static func seedSupportDemo() {
        guard var m = skiPrimaryMemory(),
              let climbing = Sport.catalog.first(where: { $0.slug == "climbing" }) else { return }
        m.supportPattern = SupportPattern(
            sportSlug: "climbing", variant: .tradAlpine,
            days: [SupportDay(weekday: .tuesday, magnitude: .medium),
                   SupportDay(weekday: .saturday, magnitude: .big)])
        writeSeedMemory(m)
        // Real off-season ski sessions from the actual season engine so the
        // lift days carry real exercises (not empty stubs) — the demo then
        // shows both the support badges AND tappable workouts.
        let athlete = AthleteState.from(m, variant: .backcountry)
        seedWeekPlan { date in
            switch Weekday.from(date: date, calendar: .current) {
            case .tuesday:
                return DayPlan(date: date, kind: .sport, title: climbing.name,
                               sport: climbing, generatedReason: "You climb on Tue (medium)")
            case .saturday:
                return DayPlan(date: date, kind: .sport, title: climbing.name,
                               sport: climbing, generatedReason: "You climb on Sat (big)")
            case .monday, .thursday:
                let idx = Weekday.from(date: date, calendar: .current) == .monday ? 0 : 1
                let w = SportSeasonGenerator.generateSession(athlete, sessionIndex: idx)
                return DayPlan(date: date, kind: .lift, title: w.title,
                               generatedWorkout: w, generatedReason: "Primary build")
            default:
                return DayPlan(date: date, kind: .rest, title: "Rest")
            }
        }
    }

    /// --seed-missed-drop-demo: a week with a PAST missed push day
    /// (no logged session) and 4 total lift days, so the missed-workout
    /// reshuffle drop-rule fires (≥4 lifts → no clean slot). The 3 future
    /// lift days carry a persisted `focus`.
    private static func seedMissedDropDemo() {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        func date(_ o: Int) -> Date { cal.date(byAdding: .day, value: o, to: today) ?? today }
        func lift(_ o: Int, _ focus: WorkoutFocus) -> DayPlan {
            DayPlan(date: date(o), kind: .lift, title: focus.title,
                    generatedWorkout: GeneratedWorkout(
                        title: focus.title, summary: "", exercises: [],
                        estimatedMinutes: 60, provenance: "seed", focus: focus),
                    generatedReason: "seed")
        }
        func rest(_ o: Int) -> DayPlan {
            DayPlan(date: date(o), kind: .rest, title: "Rest")
        }
        // 4 lift days (week-full) incl a past missed push; 3 future lifts w/ focus.
        let days = [lift(-2, .push), rest(-1), lift(0, .pull), rest(1),
                    lift(2, .legs), lift(3, .upper), rest(4)]
        let plan = WeekPlan(days: days, generatedAt: Date(), inputsHash: "ui-test-seed")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        if let data = PersistenceLog.attempt("PhaseTrainingApp encode", .plan, { try encoder.encode(plan) }) {
            UserDefaults.standard.set(data, forKey: "pt_week_plan")
        }
    }

    /// --seed-missed-move-demo: a past missed push day and 3 lift days in all,
    /// so the drop rule stays quiet. Day +2 is the only rest day whose prior
    /// day is also rest, so the autopilot moves the push there.
    private static func seedMissedMoveDemo() {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        func date(_ o: Int) -> Date { cal.date(byAdding: .day, value: o, to: today) ?? today }
        func lift(_ o: Int, _ focus: WorkoutFocus) -> DayPlan {
            DayPlan(date: date(o), kind: .lift, title: focus.title,
                    generatedWorkout: GeneratedWorkout(
                        title: focus.title, summary: "", exercises: [],
                        estimatedMinutes: 60, provenance: "seed", focus: focus),
                    generatedReason: "seed")
        }
        func rest(_ o: Int) -> DayPlan {
            DayPlan(date: date(o), kind: .rest, title: "Rest")
        }
        let days = [lift(-2, .push), rest(-1), lift(0, .pull), rest(1),
                    rest(2), lift(3, .legs), rest(4)]
        let plan = WeekPlan(days: days, generatedAt: Date(), inputsHash: "ui-test-seed")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        if let data = PersistenceLog.attempt("PhaseTrainingApp encode", .plan, { try encoder.encode(plan) }) {
            UserDefaults.standard.set(data, forKey: "pt_week_plan")
        }
    }
    #endif

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(session)
                .environmentObject(memory)
                .environmentObject(plan)
                .environmentObject(custom)
                .environmentObject(recentPicks)
                .environmentObject(tabSelection)
                .environmentObject(conv)
                .environmentObject(sportLog)
                .environmentObject(subscriptions)
                .environmentObject(activityDetection)
                .onReceive(session.$active) { active in
                    // Workout finished, discarded or abandoned: end the rest Live Activity.
                    if active == nil { RestActivityCenter.shared.sessionEnded() }
                }
                .task {
                    // Rest state is not persisted, so an activity left over from a
                    // previous process has nothing driving it.
                    RestActivityCenter.shared.appLaunched()
                }
                .task {
                    // Sync products + entitlement state once on launch.
                    // Cheap and safe to call on every cold start.
                    await subscriptions.refresh()
                }
                .task {
                    // The watch link (PLAN-watch.md). Built here rather than as
                    // a @StateObject because it needs the session store.
                    if watchSync == nil { watchSync = WatchSyncCoordinator(store: session, planStore: plan) }
                    LegacyMotionStore.removeAll()
                    if todayWidget == nil { todayWidget = TodayWidgetPublisher(planStore: plan, store: session) }
                }
                .task {
                    // Re-match imported names against the current catalog and
                    // convert a pounds-in-kg-mode era (ImportMaintenance).
                    _ = await Task.detached(priority: .utility) { () -> Int in ImportMaintenance.run() }.value
                    // Anyone who imported before the "Past workouts" setup row
                    // existed has already answered it.
                    if !memory.memory.isStated(.history), (UserDatabase.shared.importedSetsSummary()?.count ?? 0) > 0 {
                        memory.update { $0.markStated(.history) }
                    }
                }
                .task {
                    // Ski/climb narrowing: route users on an unsupported / no
                    // sport back through onboarding to pick a supported one.
                    memory.migrateToSupportedSportGate()
                }
                #if DEBUG
                .task {
                    // UITest hook (DEBUG-only): deterministically present the
                    // weekly check-in on launch so the tap-budget suite can
                    // measure that flow.
                    if ProcessInfo.processInfo.arguments.contains("--ui-test-open-weekly-checkin") {
                        tabSelection.showWeeklyCheckIn = true
                    }
                }
                #endif
                .preferredColorScheme(.dark)
                .fullScreenCover(isPresented: .constant(!memory.isOnboarded && !uiTestSkipsOnboarding)) {
                    OnboardingFlow()
                        .environmentObject(memory)
                        .environmentObject(plan)
                        .preferredColorScheme(.dark)
                }
                .sheet(isPresented: $tabSelection.showWeeklyCheckIn) {
                    WeeklyCheckInFlow(onDismiss: { tabSelection.showWeeklyCheckIn = false })
                        .environmentObject(memory)
                        .environmentObject(plan)
                        .environmentObject(sportLog)
                        .presentationBackground(Color.bg)
                }
                #if DEBUG
                .sheet(isPresented: $autoRegenerateChips) {
                    MuscleChipGeneratorView(autoRunOnAppear: true)
                        .preferredColorScheme(.dark)
                }
                #endif
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        // T1-1. Nothing regenerated on a date change, so the
                        // Monday after a quiet week left `plan` holding last
                        // week's dates, `WeekPlan.today()` nil, and Today's
                        // Start button disabled with no explanation. Runs
                        // before the async work below because everything else
                        // on this screen reads the plan. No-op when the plan
                        // already covers this week, and skipped mid-session.
                        plan.refreshForCurrentWeek(memory: memory.memory)
                        // Recovery moves with the clock: a muscle blocked or
                        // eased when the plan was built may have recovered,
                        // and a session saved yesterday must still shape
                        // today after the app sat in the background. Only
                        // the days whose recovery stamp is stale rebuild;
                        // skipped mid-session.
                        if memory.isOnboarded {
                            // A missed lift day moves before recovery runs:
                            // recovery rebuilds future lift days, so the moved
                            // day has to be in its new slot first or it skips
                            // that rebuild. Sport days stay in the check-in.
                            plan.autoApplyMissedReshuffles()
                            plan.applyRecovery(memory: memory.memory)
                        }
                        Task {
                            // Entitlement mirror first: runIfDue's pro gate
                            // reads the proKey default that refresh() writes,
                            // so a stale mirror would race the launch .task
                            // refresh. Latent while CoachEntitlement
                            // .proRequired is false; real once it flips.
                            await subscriptions.refresh()
                            InsightGenerator.runIfDue(
                                memoryStore: memory,
                                planStore: plan,
                                sessionStore: session,
                                consentGranted: coachConsentGranted
                            )
                        }
                        // On-open Health activity check ("looks like you
                        // went skiing yesterday" → Today banner). Covers
                        // cold launch too: scenePhase transitions to
                        // .active on first render. Silent when Health read
                        // access was never granted. Its own Task — the
                        // banner must not wait behind the StoreKit refresh
                        // above, which can take seconds on a bad connection.
                        if memory.isOnboarded {
                            Task {
                                await activityDetection.scan(sportLogs: sportLog.entries)
                            }
                        }
                        // Physiology capture (build 145): silent, at most
                        // hourly, and a no-op unless the user tapped
                        // "Capture recovery data". Never prompts.
                        if memory.isOnboarded {
                            Task { await PhysiologyCapture.refreshIfEnabled() }
                        }
                        promptForReviewIfEarned()
                        // Weekly full backup to the app's iCloud Drive
                        // container. No-op unless a week has passed and the
                        // lifter is signed in to iCloud Drive.
                        if memory.isOnboarded {
                            Task { await CloudBackup.runIfDue() }
                        }
                    }
                }
                .onOpenURL { url in
                    guard url.scheme == "phasetraining" else { return }
                    switch url.host {
                    case "today":     tabSelection.selected = .today
                    case "week":      tabSelection.selected = .week
                    case "progress":  tabSelection.selected = .progress
                    case "profile":   tabSelection.selected = .profile
                    case "plan-week":
                        // Notification deep link: jump to Today and pop the
                        // interactive planning flow on top.
                        tabSelection.selected = .today
                        tabSelection.showWeeklyCheckIn = true
                    case "set-lift-days":
                        // D1 — Sunday-push day-count quick action. Set the
                        // weekly lift-day count (PlanStore auto-regenerates off
                        // the memory change) and show the result on the Week tab.
                        if let n = WeeklyReminderScheduler.liftDays(fromDeepLink: url) {
                            // Floor is 1, not liftDaysRange's 0, on purpose: a
                            // day-count quick action ("2 days"…"4 days") always
                            // implies at least one lift day — "no lifting this
                            // week" goes through "Open to edit" instead.
                            let clamped = max(1, min(TrainingConstraints.liftDaysRange.upperBound, n))
                            memory.update { $0.liftDaysPerWeek = clamped }
                            tabSelection.selected = .week
                        }
                    default: break
                    }
                }
        }
    }
}
