// SessionStore.swift — saved-history persistence + active-session helpers.
//
// Saved sessions live in `user.db` via UserDatabase (sessions →
// session_exercises → session_sets, indexed on template_id and exercise
// name). The hot autosave path for the in-flight session stays on
// `pt_active_session` in UserDefaults — atomic JSON replace is fine there
// and we don't want SQLite write amplification on every keystroke.
//
// On first launch after this build, any pre-existing `pt_sessions`
// UserDefaults JSON blob is imported into user.db and the key is cleared.

import Foundation
import Combine

final class SessionStore: ObservableObject {
    private static let activeKey = "pt_active_session"
    private static let legacySavedKey = "pt_sessions"
    private static let savedMigrationFlag = "pt_sessions_migrated_v1"

    @Published var savedSessions: [SavedSession] {
        didSet { historyProfileCache = nil; importedSessionsCache = nil; lastLoggedCache = [:]; templatePreviousCache = [:] }
    }
    @Published var active: ActiveSession?
    /// PR 9 — app-level wiring: the App layer assigns this to forward
    /// abandonment entries into PlanStore. SessionStore stays plan-agnostic
    /// (it doesn't know PlanStore exists); a closure keeps the dependency
    /// pointing the right way. `saveAbandoned` invokes it after persisting.
    var onAbandonRecorded: ((AbandonedWorkoutEntry) -> Void)?
    /// A2 — fired exactly once per saved session (completed or stopped early),
    /// with `abandoned` true only below the abandonment threshold. PlanStore
    /// records the planned-vs-actual DayOutcome from it. Closure wiring keeps
    /// SessionStore plan-agnostic, same as `onAbandonRecorded`.
    var onSessionSaved: ((SavedSession, _ abandoned: Bool) -> Void)?
    /// 11c 3.2 — a Pain stop's hurt report, fired before `onSessionSaved`
    /// so the recovery rebuild it triggers already sees the report. The App
    /// layer appends it to `memory.feedback`.
    var onHurtReported: ((FeedbackEntry) -> Void)?
    /// Fired after saved history changes OUTSIDE a fresh save: a logged
    /// session edited in History or deleted. The sets behind muscle recovery
    /// changed, so RootTabView reruns `PlanStore.applyRecovery` from it.
    var onSavedHistoryEdited: (() -> Void)?
    /// Added load for a hangboard exercise from the latest max-hang test
    /// (`HangboardLoad`), keyed by exercise name. Wired by RootTabView to
    /// read MemoryStore, so SessionStore stays memory-agnostic. Nil in tests
    /// that never set it.
    var hangboardLoad: ((String) -> HangboardLoad.Prescription?)?
    /// 3c capture — fired once when a NEW active session begins (a start time
    /// not seen before, within the last few minutes), never for autosaves of
    /// the same session or a session restored on launch. The App layer hangs
    /// the one-shot coarse location fix off it. Closure wiring, same as above.
    var onSessionStarted: ((ActiveSession) -> Void)?
    /// Set when a completed workout failed to reach SQLite. Latches until the
    /// user acknowledges — losing a finished session silently is the worst
    /// failure this app has, so it must never be a one-frame condition.
    @Published var persistenceFailed = false

    private let defaults: UserDefaults
    private let userDB: UserDatabase

    init(defaults: UserDefaults = .standard, userDB: UserDatabase? = nil) {
        self.defaults = defaults
        let resolvedDB = userDB ?? UserDatabase.defaultStore()
        self.userDB = resolvedDB

        Self.migrateLegacySessionsIfNeeded(defaults: defaults, userDB: resolvedDB)
        self.savedSessions = resolvedDB.listSavedSessions()

        if let data = defaults.data(forKey: Self.activeKey),
           let session = try? Self.decoder().decode(ActiveSession.self, from: data) {
            self.active = session
        } else {
            self.active = nil
        }

        // Inactivity-reminder lifecycle on launch: if an active session was
        // restored, start the 30-min clock fresh. Otherwise drop any stale
        // scheduled notification left over from a previous run.
        if active != nil {
            InactivityReminderScheduler.scheduleForActiveSession()
        } else {
            InactivityReminderScheduler.cancel()
        }

        // An import, a deletion or the launch ImportMaintenance pass changes
        // the evidence behind historyProfile.
        importsObserver = NotificationCenter.default.addObserver(
            forName: .importedSetsDidChange, object: resolvedDB, queue: .main
        ) { [weak self] _ in
            // Not @Published, so tell observers: the History check row and
            // the "from history" pills read it.
            self?.historyProfileCache = nil
            self?.importedSessionsCache = nil
            self?.objectWillChange.send()
        }
    }

    deinit {
        if let importsObserver { NotificationCenter.default.removeObserver(importsObserver) }
    }

    // MARK: - One-shot legacy migration

    /// Imports the old UserDefaults JSON blob into UserDatabase on first
    /// launch of the SQLite-backed sessions build. Guarded by a flag so
    /// reruns are no-ops. The legacy UserDefaults key is removed after a
    /// successful import.
    private static func migrateLegacySessionsIfNeeded(defaults: UserDefaults, userDB: UserDatabase) {
        if defaults.bool(forKey: savedMigrationFlag) { return }
        defer { defaults.set(true, forKey: savedMigrationFlag) }

        guard let data = defaults.data(forKey: legacySavedKey) else { return }
        guard let legacy = try? decoder().decode([SavedSession].self, from: data) else { return }

        for session in legacy {
            userDB.saveSession(session)
        }
        defaults.removeObject(forKey: legacySavedKey)
    }

    // MARK: - Codec

    private static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        return e
    }

    private static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return d
    }

    // MARK: - Active session (UserDefaults; hot autosave path)

    func loadActive() -> ActiveSession? {
        guard let data = defaults.data(forKey: Self.activeKey) else { return nil }
        return try? Self.decoder().decode(ActiveSession.self, from: data)
    }

    func saveActive(_ session: ActiveSession) {
        let isNewStart = active?.startTime != session.startTime
            && abs(session.startTime.timeIntervalSinceNow) < 5 * 60
        active = session
        if let data = PersistenceLog.attempt("SessionStore encode", .data, { try Self.encoder().encode(session) }) {
            defaults.set(data, forKey: Self.activeKey)
        }
        // Reset the "forgot to finish" reminder clock on every mutation.
        // The 30-min trigger fires only if no further activity follows.
        InactivityReminderScheduler.scheduleForActiveSession()
        if isNewStart { onSessionStarted?(session) }
    }

    func clearActive() {
        active = nil
        defaults.removeObject(forKey: Self.activeKey)
        InactivityReminderScheduler.cancel()
    }

    /// Drop the live @Published state after a full data wipe. The on-disk rows
    /// are removed by `MemoryStore.wipeAllUserData()` → `UserDatabase.wipeAll()`;
    /// this just clears the in-memory cache so the UI doesn't flash stale
    /// sessions before the app drops back to onboarding.
    func clearInMemoryState() {
        savedSessions = []
        active = nil
    }

    // MARK: - Saved sessions (SQLite via UserDatabase)

    /// Replaces the entire saved-history list. Used by Backup restore.
    func saveAll(_ sessions: [SavedSession]) {
        userDB.clearAllSessions()
        for session in sessions {
            userDB.saveSession(session)
        }
        savedSessions = userDB.listSavedSessions()
    }

    func deleteSession(id: TimeInterval) {
        userDB.deleteSession(startTime: Date(timeIntervalSince1970: id))
        savedSessions = userDB.listSavedSessions()
        onSavedHistoryEdited?()
    }

    /// Re-read saved history + active session from their stores. Used after a
    /// destructive backup-restore so this already-instantiated store reflects
    /// the imported data without an app relaunch.
    func reload() {
        savedSessions = userDB.listSavedSessions()
        active = loadActive()
    }

    /// Upsert one already-saved session with edits (weight / reps / rpe /
    /// done) intact. UserDatabase.saveSession is upsert-by-start_time so
    /// the row is replaced in place; the @Published list is refreshed so
    /// SwiftUI rebinds. Used by HistoryScreen's set-level edit flow.
    func updateSession(_ session: SavedSession) {
        // CompleteScreen patches feel/note through here on every keystroke;
        // only a change to the logged work moves recovery.
        let setsChanged = savedSessions.first { $0.id == session.id }?.exercises != session.exercises
        userDB.saveSession(session)
        savedSessions = userDB.listSavedSessions()
        if setsChanged { onSavedHistoryEdited?() }
    }

    func clearSavedSessions() {
        userDB.clearAllSessions()
        savedSessions = []
    }

    // MARK: - Phase 13f: coach workout-diff applies to a live session
    //
    // If the user has already started the day's workout, the coach's swap/
    // adjust operations must reach the ActiveSession too, or the user keeps
    // logging against the old exercises until they restart.
    //
    // Rules:
    //   - Only a session for the card's day takes the diff. A workout logged
    //     after the fact belongs to `loggedFor.start`'s day.
    //   - Only the slots the diff changed touch the session. A row the user
    //     swapped or added in the Log screen, and every row the diff left
    //     alone, stays as it is (user model 2.26).
    //   - A changed slot keeps its LoggedSets (especially done=true) and takes
    //     the new targetSets, targetReps, rep band and rest. The same exercise
    //     on the same band keeps the reps the session asked for.
    //   - The row's name, unit and history change only when the diff changes the
    //     slot's exercise, so a Log screen swap survives a sets, reps or rest
    //     edit (workout generator 4.29).
    //   - The hold label comes from the plan slot, and only when the row holds
    //     the slot's exercise, so a card on a hold the lifter swapped away in
    //     Log never brings it back (workout generator 4.31). A swap card can
    //     carry the old reps text over: timed text stays, because the plan
    //     keeps it only where it fits the new exercise (4.36, 4.40), and any
    //     other carried text ("40-60 ft") is left off the row.
    //   - An added slot gets a fresh LoggedExercise after the row of the slot
    //     before it, with its own last note and hold label. A slot the card
    //     edited but the session holds no row for lands here too, for example
    //     in a freestyle session (workout generator 4.35).
    //   - A removed slot's row is dropped UNLESS the user logged sets there.

    /// True when a session is live and belongs to `day`. A workout logged
    /// after the fact belongs to the day it happened.
    func activeSessionIsFor(day: Date) -> Bool {
        guard let active else { return false }
        return Calendar.current.isDate(active.loggedFor?.start ?? active.startTime, inSameDayAs: day)
    }

    /// Returns true if the diff applied to the active session, false if no
    /// active session existed or the session belongs to another day.
    @discardableResult
    func applyWorkoutDiffToActiveSession(_ diff: WorkoutDiff, forDay day: Date) -> Bool {
        guard activeSessionIsFor(day: day), var current = active else { return false }

        // Match by stable slot id FIRST. A coach swap keeps the slot id (see
        // WorkoutDiff.apply) so the logged sets survive the swap. The session's
        // LoggedExercise.id is either the generator id (real sessions) or
        // "gex-<id>" (rows this method added), so try both. Fall back to
        // case-insensitive name for a row whose id is no slot of the diff.
        let slotIds = Set((diff.before.exercises + diff.after.exercises).flatMap { [$0.id, "gex-\($0.id)"] })
        var rows = current.exercises
        func rowIndex(slot id: String, name: String) -> Int? {
            rows.firstIndex { $0.id == id || $0.id == "gex-\(id)" }
                ?? rows.firstIndex { !slotIds.contains($0.id) && $0.name.lowercased() == name.lowercased() }
        }
        func sameRow(_ a: GeneratedExercise, _ b: GeneratedExercise) -> Bool {
            a.name == b.name && a.sets == b.sets && a.reps == b.reps && a.restSeconds == b.restSeconds
                && a.repBand == b.repBand
        }

        func label(for gex: GeneratedExercise, prior: GeneratedExercise?) -> String? {
            let carriedOver = prior.map { $0.name != gex.name && $0.reps == gex.reps } ?? false
            if carriedOver && HoldProtocol.parse(gex.reps) == nil { return nil }
            return ExerciseTemplate.nonNumeric(gex.reps)
        }

        let afterIds = Set(diff.after.exercises.map(\.id))
        for gone in diff.before.exercises where !afterIds.contains(gone.id) {
            if let i = rowIndex(slot: gone.id, name: gone.name), !rows[i].sets.contains(where: \.done) {
                rows.remove(at: i)
            }
        }

        let beforeById = Dictionary(diff.before.exercises.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for (n, gex) in diff.after.exercises.enumerated() {
            let prior = beforeById[gex.id]
            if let prior, sameRow(prior, gex) { continue }
            if let i = rowIndex(slot: gex.id, name: prior?.name ?? gex.name) {
                var updated = rows[i]
                let keepsExercise = prior?.name == gex.name
                    || updated.name.caseInsensitiveCompare(gex.name) == .orderedSame
                let keepsBandReps = gex.repBand != nil && updated.repBand == gex.repBand && keepsExercise
                if !keepsExercise {
                    let picked = CoachDatabase.shared.listExercises(search: gex.name)
                        .first { $0.name.caseInsensitiveCompare(gex.name) == .orderedSame }
                    updated.unit = picked.map {
                        LoggedExercise.unit(for: LoggedExercise.equipmentCategory(forPicked: $0))
                    } ?? "lbs"
                    updated.type = picked?.modality
                    updated.prevSets = previousSets(forExerciseNamed: gex.name)
                    updated.lastNote = lastNote(forExerciseNamed: gex.name)
                    updated.name = gex.name
                }
                if prior?.reps != gex.reps || prior?.name != gex.name {
                    let isCardsExercise = updated.name.caseInsensitiveCompare(gex.name) == .orderedSame
                    updated.repsLabel = isCardsExercise ? label(for: gex, prior: prior) : nil
                }
                updated.targetSets = max(1, gex.sets)
                if !keepsBandReps {
                    updated.targetReps = Int(gex.reps.prefix(while: { $0.isNumber })) ?? updated.targetReps
                }
                updated.repBand = gex.repBand
                updated.rest = gex.restSeconds
                while updated.sets.count < updated.targetSets {
                    updated.sets.append(LoggedSet(num: updated.sets.count + 1, weight: "", reps: "", rpe: "", done: false))
                }
                rows[i] = updated
            } else {
                let target = max(1, gex.sets)
                let fresh = LoggedExercise(
                    id: "gex-\(gex.id)",
                    name: gex.name,
                    type: nil,
                    unit: CoachDatabase.shared.listExercises(search: gex.name)
                        .first { $0.name.caseInsensitiveCompare(gex.name) == .orderedSame }
                        .map { LoggedExercise.unit(for: LoggedExercise.equipmentCategory(forPicked: $0)) } ?? "lbs",
                    targetSets: target,
                    targetReps: Int(gex.reps.prefix(while: { $0.isNumber })) ?? 8,
                    rest: gex.restSeconds,
                    sets: (0..<target).map { LoggedSet(num: $0 + 1, weight: "", reps: "", rpe: "", done: false) },
                    prevSets: previousSets(forExerciseNamed: gex.name),
                    lastNote: lastNote(forExerciseNamed: gex.name),
                    repsLabel: label(for: gex, prior: prior),
                    repBand: gex.repBand
                )
                if n == 0 {
                    rows.insert(fresh, at: 0)
                } else if let a = rowIndex(slot: diff.after.exercises[n - 1].id,
                                           name: diff.after.exercises[n - 1].name) {
                    rows.insert(fresh, at: a + 1)
                } else {
                    rows.append(fresh)
                }
            }
        }

        current.exercises = rows
        if diff.before.title != diff.after.title { current.name = diff.after.title }
        saveActive(current)
        return true
    }

    // MARK: - History rollover

    /// Newest saved session matching `templateId`, or nil. Indexed query in
    /// UserDatabase (template_id, start_time DESC) — replaces an O(N) scan.
    func getPreviousSession(templateId: String) -> SavedSession? {
        return userDB.previousSession(templateId: templateId)
    }

    /// Prior sets for an exercise looked up by NAME rather than template id.
    /// Used by the mid-workout swap, where the replacement exercise has no
    /// position in the current template's history — carrying the replaced
    /// exercise's `prevSets` forward would make the progression pill prescribe
    /// a load derived from a different lift.
    func previousSets(forExerciseNamed name: String) -> [LoggedSet] {
        return userDB.mostRecentExerciseByName(name)?.sets ?? []
    }

    /// The newest saved or imported note for an exercise, shown as "Last time".
    func lastNote(forExerciseNamed name: String) -> String? {
        userDB.lastExerciseNote(name: name, exerciseId: ExerciseLookupCache.shared.exercise(forName: name)?.id)
    }

    /// `row` after the lifter swaps it to `picked` in Log. Logged sets, targets
    /// and the lifter's own note stay (the work was done, under a different
    /// label).
    ///
    /// `prevSets` and `unit` MUST be re-derived, not carried over: they belong
    /// to the exercise being replaced. Leaving prevSets made the progression
    /// pill prescribe a load computed from a different lift ("SUGGESTED · 190 lb
    /// · +5" for a movement the user has never performed) and the per-row "Last"
    /// column show the old exercise's numbers. The hold label and last note
    /// belong to it too (workout generator 4.31).
    func swappedRow(_ row: LoggedExercise, to picked: Exercise) -> LoggedExercise {
        var updated = row
        updated.name = picked.name
        if let modality = picked.modality, !modality.isEmpty {
            updated.type = picked.modalityLabel
        }
        updated.unit = LoggedExercise.unit(for: LoggedExercise.equipmentCategory(forPicked: picked))
        updated.prevSets = previousSets(forExerciseNamed: picked.name)
        updated.lastNote = lastNote(forExerciseNamed: picked.name)
        if row.name.caseInsensitiveCompare(picked.name) != .orderedSame {
            updated.repsLabel = nil
        }
        return updated
    }

    /// The row Log adds when the lifter picks an exercise mid-session: 3 sets of
    /// 8 with 90 s rest, plus the last sets and last note for that exercise.
    func pickedRow(_ picked: Exercise) -> LoggedExercise {
        LoggedExercise(
            id: "ad-hoc-\(UUID().uuidString.prefix(8))",
            name: picked.name,
            type: (picked.modality?.isEmpty == false) ? picked.modalityLabel : nil,
            unit: LoggedExercise.unit(for: LoggedExercise.equipmentCategory(forPicked: picked)),
            targetSets: 3,
            targetReps: 8,
            rest: 90,
            sets: (1...3).map { LoggedSet(num: $0, weight: "", reps: "", rpe: "", done: false) },
            prevSets: previousSets(forExerciseNamed: picked.name),
            lastNote: lastNote(forExerciseNamed: picked.name)
        )
    }

    /// `HistoryProfile` over saved sessions plus imported sets, built on first
    /// use and dropped when either changes. Rows render this per exercise, so
    /// it must not rebuild per call.
    private var historyProfileCache: HistoryProfile?
    private var importsObserver: NSObjectProtocol?

    var historyProfile: HistoryProfile {
        if let historyProfileCache { return historyProfileCache }
        let built = HistoryProfile.build(sessions: savedSessions, imported: userDB.allImportedSets(), now: Date())
        historyProfileCache = built
        return built
    }

    /// Imported sets as read-only sessions (`ImportedHistorySessions`),
    /// cached per unit and dropped with `historyProfileCache`.
    private var importedSessionsCache: (usesImperial: Bool, sessions: [SavedSession])?

    func importedSessions(usesImperial: Bool) -> [SavedSession] {
        if let c = importedSessionsCache, c.usesImperial == usesImperial { return c.sessions }
        let excluded = Set(historyProfile.audit.flags.map(\.id))
        let built = ImportedHistorySessions.build(imported: userDB.allImportedSets(),
                                                  excluded: excluded, usesImperial: usesImperial)
        importedSessionsCache = (usesImperial, built)
        return built
    }

    /// What History and Progress show: native sessions plus imported ones,
    /// newest first. Everything that writes or plans keeps `savedSessions`.
    func displaySessions(usesImperial: Bool) -> [SavedSession] {
        let imported = importedSessions(usesImperial: usesImperial)
        guard !imported.isEmpty else { return savedSessions }
        return (savedSessions + imported).sorted { $0.startTime > $1.startTime }
    }

    /// Imported workouts (Health, CSV cardio) for the History list only.
    /// They carry no sets, so they stay out of `displaySessions`.
    func historyImportedWorkouts() -> [ImportedWorkout] {
        userDB.allImportedWorkouts()
    }

    /// Best weight in lb per (exercise, reps) across imported sessions, the
    /// baseline imported history adds to PR detection.
    private func importedBests(usesImperial: Bool) -> [String: [Int: Double]] {
        var best: [String: [Int: Double]] = [:]
        for s in importedSessions(usesImperial: usesImperial) {
            for ex in s.exercises {
                for set in ex.sets {
                    guard let r = set.repsValue, r > 0, let w = set.weightValue, w > 0 else { continue }
                    best[ex.name, default: [:]][r] = max(best[ex.name]?[r] ?? 0, w * ex.lbPerUnit)
                }
            }
        }
        return best
    }

    /// The saved session a row's `prevSets` were carried from: the newest
    /// saved exercise with this name and exactly these sets. Its target reps
    /// are what the plan note's `LastAttempt` reads, so the suggestion pill
    /// judges last session against what last session asked. Nil when the
    /// sets are empty or no saved row matches.
    func previousSession(forExerciseNamed name: String,
                         prevSets: [LoggedSet]) -> ProgressionSuggestion.PreviousSession? {
        guard !prevSets.isEmpty else { return nil }
        let key = name.lowercased()
        var found: ProgressionSuggestion.PreviousSession?
        for session in savedSessions where session.startTime > (found?.date ?? .distantPast) {
            guard let ex = session.exercises.first(where: {
                $0.name.lowercased() == key && $0.sets == prevSets
            }) else { continue }
            found = .init(targetReps: ex.targetReps, date: session.startTime)
        }
        return found
    }

    /// What a row was last done as: the row and the saved session it came from.
    struct LastLogged {
        let exercise: LoggedExercise
        let previous: ProgressionSuggestion.PreviousSession?
    }

    private struct LastLoggedKey: Hashable {
        let templateId: String
        let rowId: String
        let name: String
    }

    // Not @Published. Dropped with `savedSessions`: every session write
    // reaches the database before that property is assigned.
    private var lastLoggedCache: [LastLoggedKey: LastLogged?] = [:]
    private var templatePreviousCache: [String: SavedSession?] = [:]

    private func templatePrevious(_ templateId: String) -> SavedSession? {
        if let hit = templatePreviousCache[templateId] { return hit }
        let found = getPreviousSession(templateId: templateId)
        templatePreviousCache[templateId] = .some(found)
        return found
    }

    /// The row's last logged exercise: the same row of the newest session of
    /// this template, else the newest working log of the same name. The Today
    /// tile and `buildSession` both read it, so they cannot disagree.
    func lastLogged(for ex: ExerciseTemplate, templateId: String) -> LastLogged? {
        let key = LastLoggedKey(templateId: templateId, rowId: ex.id, name: ex.name.lowercased())
        if let hit = lastLoggedCache[key] { return hit }
        let prevEx = templatePrevious(templateId)?.exercises.first(where: {
            $0.id == ex.id && $0.name.caseInsensitiveCompare(ex.name) == .orderedSame
        })
            ?? userDB.mostRecentExerciseByName(ex.name)
        let found = prevEx.map {
            LastLogged(exercise: $0,
                       previous: previousSession(forExerciseNamed: $0.name, prevSets: $0.sets))
        }
        lastLoggedCache[key] = .some(found)
        return found
    }

    /// The reps a session of this template will ask for. A rep-band row reads
    /// its last session; any other row asks for `targetReps`.
    func askedReps(for ex: ExerciseTemplate, templateId: String) -> Int {
        guard ex.repBand != nil else { return ex.targetReps }
        let last = lastLogged(for: ex, templateId: templateId)
        return ProgressionSuggestion.askedReps(
            targetReps: ex.targetReps, repBand: ex.repBand,
            prevSets: last?.exercise.sets ?? [], unit: ex.unit,
            previous: last?.previous,
            adjustment: historyProfile.profile(forExerciseNamed: ex.name)?.autoregulation ?? .neutral)
    }

    /// Build a fresh ActiveSession from the named template, pulling prior set
    /// weight + reps forward when available. Mirrors `data.jsx:51-77`.
    func createSession(templateId: String) -> ActiveSession {
        guard let tmpl = WorkoutTemplate.byId(templateId) else {
            return ActiveSession(
                templateId: templateId,
                name: "",
                category: "",
                startTime: Date(),
                exercises: [],
                feel: nil,
                note: nil
            )
        }

        return buildSession(templateId: templateId,
                            name: tmpl.name,
                            category: tmpl.category,
                            exercises: tmpl.exercises)
    }

    /// Build a fresh ActiveSession from an ad-hoc template (e.g. one assembled
    /// from coach.db). Same prev-pull semantics as the templateId path.
    func createSession(from tmpl: WorkoutTemplate) -> ActiveSession {
        return buildSession(templateId: tmpl.id,
                            name: tmpl.name,
                            category: tmpl.category,
                            exercises: tmpl.exercises)
    }

    /// Template id for a session built as you go: no plan, exercises added
    /// from the picker in Log.
    static let freestyleTemplateId = "freestyle"

    /// An empty session the user fills from the picker ("Freestyle" on Today).
    func createFreestyleSession() -> ActiveSession {
        buildSession(templateId: Self.freestyleTemplateId,
                     name: "Freestyle",
                     category: "Built as you go",
                     exercises: [])
    }

    /// Shared session-construction body. Pulls prev autofill in two passes:
    ///
    ///   1. templateId-match — UserDatabase.previousSession on (template_id).
    ///   2. cross-template name match — UserDatabase.mostRecentExerciseByName
    ///      for any exercise that pass 1 didn't fill. Walks the indexed
    ///      (name, session_start DESC) ordering and returns the most recent
    ///      occurrence that has at least one completed set with weight.
    ///
    /// Closes leak #2 from the loop audit: progressive-overload signal flows
    /// even when the workout shape changes week to week. Two indexed lookups
    /// replace an O(N) + O(N×M) pair of cross-session scans.
    private func buildSession(templateId: String,
                              name: String,
                              category: String,
                              exercises: [ExerciseTemplate]) -> ActiveSession {
        let logged: [LoggedExercise] = exercises.map { ex in
            let last = lastLogged(for: ex, templateId: templateId)
            let prevEx = last?.exercise
            let previous = last?.previous
            let profile = historyProfile.profile(forExerciseNamed: ex.name)
            let asked = ProgressionSuggestion.askedReps(
                targetReps: ex.targetReps, repBand: ex.repBand,
                prevSets: prevEx?.sets ?? [], unit: ex.unit, previous: previous,
                adjustment: profile?.autoregulation ?? .neutral)

            // The weight boxes match the suggestion pill. Never logged here:
            // the pill's load from proven strength (imports included). Logged
            // at very different reps (the goal re-bands rows): the pill's load
            // for today's reps, with today's reps. A rep band: the pill's load
            // and the reps asked today. Otherwise last session's sets.
            let suggestion = ex.unit == LoggedExercise.bodyweightUnit ? nil
                : ProgressionSuggestion.suggest(
                    prevSets: prevEx?.sets ?? [], targetReps: asked,
                    exerciseName: ex.name, unit: ex.unit,
                    profile: profile, previous: previous, repBand: ex.repBand)
            let historyLoad = suggestion?.suggestedWeightString
            let repGap = suggestion?.basis == .repRemap

            // A max-hang test prescribes the added load on the hangboard
            // protocols it covers, over last session's weights: the test is
            // the newer, deliberate measurement. An assisted load (negative)
            // stays blank, since a weight box cannot hold a negative; the
            // Log pill says how much to take off.
            let hangLoad = ex.unit == LoggedExercise.bodyweightUnit
                ? hangboardLoad?(ex.name).flatMap { $0.addedLb > 0 ? $0.addedLb : nil }
                : nil

            // Last session's working sets only: its ramp rows are not the
            // targets for today's first working set.
            let prevWorking = (prevEx?.sets ?? []).filter { $0.countsForStrength }
            let working: [LoggedSet] = (0..<ex.targetSets).map { i in
                let prevSet: LoggedSet? = prevWorking.indices.contains(i) ? prevWorking[i] : nil
                if let hangLoad {
                    return LoggedSet(num: i + 1, weight: Self.weightString(hangLoad),
                                     reps: prevSet.map { $0.reps } ?? String(asked),
                                     rpe: "", done: false)
                }
                if let historyLoad, prevEx == nil || repGap || ex.repBand != nil {
                    return LoggedSet(num: i + 1, weight: historyLoad, reps: String(asked),
                                     rpe: "", done: false)
                }
                return LoggedSet(
                    num: i + 1,
                    weight: prevSet.map { $0.weight } ?? "",
                    reps: prevSet.map { $0.reps } ?? String(asked),
                    rpe: "",
                    done: false
                )
            }
            let ramp = ex.unit == LoggedExercise.bodyweightUnit ? []
                : Self.warmUpRows(ex.warmUpSets ?? [], firstWorkingWeight: working.first?.weight ?? "", unit: ex.unit)
            let sets: [LoggedSet] = (ramp + working).enumerated().map { i, set in
                var numbered = set
                numbered.num = i + 1
                return numbered
            }
            return LoggedExercise(
                id: ex.id,
                name: ex.name,
                type: ex.type,
                unit: ex.unit,
                targetSets: ex.targetSets,
                targetReps: asked,
                rest: ex.rest,
                sets: sets,
                prevSets: prevEx?.sets ?? [],
                rpe: ex.rpe,
                tempo: ex.tempo,
                supersetGroup: ex.supersetGroup,
                lastNote: lastNote(forExerciseNamed: ex.name),
                repsLabel: ex.repsLabel,
                repBand: ex.repBand
            )
        }

        return ActiveSession(
            templateId: templateId,
            name: name,
            category: category,
            startTime: Date(),
            exercises: logged,
            feel: nil,
            note: nil
        )
    }

    /// Warm-up rows for a generated ramp: each step's reps, at its percent of
    /// the first working set's weight rounded to a loadable step (5 lb, 2.5 kg).
    /// A missing or unparsable working weight leaves the weight box empty. Rows
    /// carry `setType = .warmup`, so PR, volume and e1RM math skip them.
    static func warmUpRows(_ ramp: [WarmUpSet], firstWorkingWeight: String, unit: String) -> [LoggedSet] {
        let working = Double(firstWorkingWeight.trimmingCharacters(in: .whitespaces)).flatMap { $0 > 0 ? $0 : nil }
        let step = unit.lowercased() == "kg" ? 2.5 : 5.0
        return ramp.map { w in
            var weight = ""
            if let working {
                let loadable = max(step, (working * Double(w.loadPctOfWorking) / 100 / step).rounded() * step)
                weight = weightString(loadable)
            }
            return LoggedSet(num: 0, weight: weight, reps: String(w.reps), rpe: "", done: false, setType: .warmup)
        }
    }

    /// "5", "12.5": a weight box value without a trailing ".0".
    static func weightString(_ lb: Double) -> String {
        lb.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(lb))" : String(format: "%.1f", lb)
    }

    /// Persist a completed session: insert into SQLite, prepend to the
    /// @Published cache, clear active.
    @discardableResult
    func saveCompleted(_ active: ActiveSession, feel: String?, note: String?,
                       mood: String? = nil, endTime: Date = Date()) -> SavedSession {
        let saved = commitCompleted(active, feel: feel, note: note, mood: mood, endTime: endTime)
        onSessionSaved?(saved, false)
        return saved
    }

    /// The write itself, with no hook. `saveAbandoned` goes through here so
    /// the outcome hook fires once, after the abandonment verdict is known.
    private func commitCompleted(_ active: ActiveSession, feel: String?, note: String?,
                                 mood: String? = nil, endTime: Date) -> SavedSession {
        // A workout logged after the fact keeps the time it happened, not the
        // time spent logging it. The start is the session id, so a clash with
        // a saved session moves it by a second.
        var active = active
        var endTime = endTime
        if let past = active.loggedFor {
            var start = past.start
            let taken = Set(savedSessions.map(\.id))
            while taken.contains(start.timeIntervalSince1970) { start.addTimeInterval(1) }
            active.startTime = start
            endTime = start.addingTimeInterval(Double(past.minutes) * 60)
        }
        let duration = max(0, Int(endTime.timeIntervalSince(active.startTime)))
        let saved = SavedSession(
            templateId: active.templateId,
            name: active.name,
            category: active.category,
            startTime: active.startTime,
            exercises: active.exercises,
            feel: feel,
            note: note,
            mood: mood,
            endTime: endTime,
            duration: duration,
            healthWriter: active.healthWriter
        )
        // A failed write used to be invisible: saveSession swallowed it and this
        // still returned a SavedSession, so CompleteScreen showed the summary
        // and the workout vanished at next launch. Keep the in-memory insert
        // (the user's work stays on screen) but flag it loudly.
        if !userDB.saveSession(saved) {
            persistenceFailed = true
        }
        savedSessions.insert(saved, at: 0)
        clearActive()
        return saved
    }

    /// PR 9 — persist an abandoned session: the partial work goes
    /// through the exact same completed path (its sets are real
    /// history), then the plan-layer AbandonedWorkoutEntry is recorded
    /// on PlanStore via the app-level wiring hook. `feel`/`note` carry
    /// the abandon reason label + note so History renders them like any
    /// other session.
    @discardableResult
    func saveAbandoned(_ active: ActiveSession, reason: AbandonReason,
                       note: String?, hurtAreas: [String] = [],
                       endTime: Date = Date()) -> SavedSession {
        var abandonNote = "Stopped early: \(reason.label)"
        if let note, !note.isEmpty { abandonNote += ": \(note)" }
        let saved = commitCompleted(active, feel: reason.label, note: abandonNote, endTime: endTime)

        // Completion ratio: done / total across every planned set,
        // computed at save time (spec §5 — no schema change needed).
        let stats = stats(for: active)
        let ratio = stats.totalSets > 0
            ? Double(stats.doneSets) / Double(stats.totalSets)
            : 0.0

        // Only below the threshold is this an abandonment; a Stop-early
        // tap on a ≥70% session is a completed (if short) workout.
        let isAbandonment = ratio < AbandonedWorkoutEntry.abandonmentThreshold
        defer { onSessionSaved?(saved, isAbandonment) }
        if let hurt = AbandonedWorkoutEntry.painFeedback(reason: reason, hurtAreas: hurtAreas,
                                                         sessionId: active.templateId, at: endTime) {
            onHurtReported?(hurt)
        }
        if isAbandonment {
            onAbandonRecorded?(
                AbandonedWorkoutEntry(
                    date: Calendar.current.startOfDay(for: active.startTime),
                    plannedTitle: active.name,
                    reason: reason,
                    completionRatio: ratio,
                    note: note,
                    hurtAreas: hurtAreas
                )
            )
        }
        return saved
    }

    // MARK: - PRs (SQL-aggregated)
    //
    // Prior best-weight-per-(exercise,reps) lookup goes through one indexed
    // SQL query (`bestWeightsByExerciseAndReps`), replacing the O(N×M×K)
    // nested walk over savedSessions. The PR-emission loop still runs in
    // Swift — its inputs are either a live ActiveSession's exercises (not
    // in DB yet) or a single SQL fetch of qualifying-set rows.

    /// A set beats the prior best only by more than this many lb. Imported
    /// weights are rounded to 0.1 in the display unit (up to 0.11 lb off), so
    /// 135 lb imported as 61.2 kg must not make a native 135 lb set a PR.
    private static let prMarginLb = 0.2

    /// A prior best in lb, back in the row's unit. Rounded to 4 decimals so a
    /// 100 kg best reads 100 after the round trip and the gain shows "+5".
    private static func inRowUnit(_ lb: Double, lbPerUnit: Double) -> Double {
        (lb / lbPerUnit * 10_000).rounded() / 10_000
    }

    /// Personal records achieved by `exercises` — completed sets whose weight
    /// at given rep count beats every prior set of the same exercise (matched
    /// by name, ACROSS all templates) in stored history. Used by
    /// CompleteScreen to celebrate before save commits, and by post-save
    /// surfaces.
    ///
    /// `excludingSessionId` lets a post-save call self-exclude when the
    /// current session is already in user.db.
    func personalRecords(in exercises: [LoggedExercise],
                         excludingSessionId: TimeInterval? = nil,
                         sessionDate: Date = Date(),
                         usesImperial: Bool = true) -> [PersonalRecord] {
        var best = userDB.bestWeightsByExerciseAndReps(
            excludingSessionStart: excludingSessionId.map { Int64($0) }
        )
        for (name, byReps) in importedBests(usesImperial: usesImperial) {
            best[name, default: [:]].merge(byReps, uniquingKeysWith: max)
        }

        var out: [PersonalRecord] = []
        var emitted: Set<String> = []
        for ex in exercises {
            // Warmup sets excluded — never count as PRs.
            for set in ex.sets where set.done && set.countsForStrength {
                let reps = set.repsValue ?? 0
                let weight = set.weightValue ?? 0
                guard reps > 0, weight > 0 else { continue }
                let priorLb = best[ex.name]?[reps] ?? 0
                guard weight * ex.lbPerUnit > priorLb + Self.prMarginLb else { continue }
                let prior = Self.inRowUnit(priorLb, lbPerUnit: ex.lbPerUnit)
                let key = "\(ex.name)|\(reps)"
                if emitted.contains(key) { continue }
                emitted.insert(key)
                out.append(PersonalRecord(
                    exerciseName: ex.name,
                    reps: reps,
                    weight: weight,
                    previousBest: prior > 0 ? prior : nil,
                    date: sessionDate,
                    lbPerUnit: ex.lbPerUnit
                ))
            }
        }
        return out
    }

    /// All PR events across saved history, newest first. Replays the
    /// running-best walk over a single indexed SQL fetch of qualifying
    /// completed sets (ordered by session_start ASC). One emission per
    /// (exercise, reps) pair per session.
    ///
    /// Used by ProgressScreen's PR feed + per-exercise sparklines.
    func allPersonalRecords(usesImperial: Bool = true) -> [PersonalRecord] {
        // Imported sets join the walk as rows at their session start, so a
        // Fitbod best sets the baseline the first native set has to beat.
        var imported: [UserDatabase.PRSetRow] = []
        for s in importedSessions(usesImperial: usesImperial).reversed() {
            for ex in s.exercises {
                for set in ex.sets {
                    guard let r = set.repsValue, r > 0, let w = set.weightValue, w > 0 else { continue }
                    imported.append(UserDatabase.PRSetRow(name: ex.name, reps: r, weight: w,
                                                          lbPerUnit: ex.lbPerUnit,
                                                          sessionStart: Int64(s.startTime.timeIntervalSince1970)))
                }
            }
        }
        let native = userDB.qualifyingSetsForPRs()
        let rows = imported.isEmpty ? native
            : (imported + native).enumerated()
                .sorted { ($0.element.sessionStart, $0.offset) < ($1.element.sessionStart, $1.offset) }
                .map(\.element)
        var best: [String: [Int: Double]] = [:]
        var events: [PersonalRecord] = []
        var currentSession: Int64 = .min
        var emitted: Set<String> = []

        for r in rows {
            if r.sessionStart != currentSession {
                currentSession = r.sessionStart
                emitted = []
            }
            let priorLb = best[r.name, default: [:]][r.reps] ?? 0
            let weightLb = r.weight * r.lbPerUnit
            guard weightLb > priorLb + Self.prMarginLb else { continue }
            let prior = Self.inRowUnit(priorLb, lbPerUnit: r.lbPerUnit)
            let key = "\(r.name)|\(r.reps)"
            if !emitted.contains(key) {
                emitted.insert(key)
                events.append(PersonalRecord(
                    exerciseName: r.name,
                    reps: r.reps,
                    weight: r.weight,
                    previousBest: prior > 0 ? prior : nil,
                    date: Date(timeIntervalSince1970: TimeInterval(r.sessionStart)),
                    lbPerUnit: r.lbPerUnit
                ))
            }
            best[r.name, default: [:]][r.reps] = weightLb
        }
        return events.reversed()
    }

    // MARK: - Stats

    /// Mirrors `data.jsx:80-92` — total/done set counts + 1-decimal avg RPE.
    /// Returns `"-"` for `avgRpe` when no done-set has a numeric RPE.
    func stats(for session: ActiveSession) -> SessionStats {
        var totalSets = 0
        var doneSets = 0
        var totalRpe: Double = 0
        var rpeCount = 0

        for ex in session.exercises {
            for s in ex.sets {
                totalSets += 1
                if s.done {
                    doneSets += 1
                    if !s.rpe.isEmpty, let v = Double(s.rpe), !v.isNaN {
                        totalRpe += v
                        rpeCount += 1
                    }
                }
            }
        }

        let avgRpe: String
        if rpeCount > 0 {
            let avg = totalRpe / Double(rpeCount)
            avgRpe = String(format: "%.1f", avg)
        } else {
            avgRpe = "-"
        }
        return SessionStats(totalSets: totalSets, doneSets: doneSets, avgRpe: avgRpe)
    }
}
