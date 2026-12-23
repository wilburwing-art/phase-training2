// TrainingMemory.swift — long-lived user profile + history substrate.
// Persisted via MemoryStore under UserDefaults key `pt_training_memory`.
//
// Owns everything the rules-based planner (Phase 10) and the future coach
// (Phase 13) need to reason about: who the user is, what they want, what's
// happened, what hurt. Schema is versioned via `schemaVersion`; readers do a
// best-effort decode and tolerate missing fields by falling back to defaults.
//
// FeedbackEntry / SorenessEntry / WeeklyCheckIn are stub-shaped here. Phases 11
// and 12 flesh them out — the names + ID-stable round-trip stay stable.

import Foundation

// MARK: - Top-level

struct TrainingMemory: Codable {
    var schemaVersion: Int = 7

    // Long-term goals (1-2 active). Curated templates; progress computed
    // from existing stores (best e1RM, bodyweight log, sport history).
    var userGoals: [UserGoal] = []

    // Identity / intent
    var sports: [Sport] = []
    var primarySport: Sport? = nil
    /// Per-sport season. Allows pre-season skiing + year-round climbing simultaneously.
    var seasonsBySport: [Sport: SeasonPhase] = [:]
    /// The SUPPORT sport's declared weekly load (primary/support model —
    /// PLAN-primary-support.md). When set, the planner reflows the primary
    /// lift week AROUND these days instead of just placing a crude placeholder
    /// (the `applySecondarySportPromotion` path). Persisted INTENT only: the
    /// scheduled week is always re-derived from this by SupportScheduler.
    /// nil = single-sport user (no change to shipped behavior).
    var supportPattern: SupportPattern? = nil
    /// How a ski primary skis: resort, backcountry, ski mountaineering or
    /// park (2026-11). The engine has carried all four since M1
    /// (`PhaseRule.applyingVariantOverride`); until this field nothing could
    /// choose anything but resort. Nil means the sport's default.
    var skiDiscipline: SportVariant? = nil
    /// The months each sport is in season, as the user set them. Persisted
    /// intent: the phase on any date is derived from it by `SeasonTimeline`.
    /// Empty = no calendar set for that sport.
    var seasonMonthsBySport: [Sport: SeasonMonths] = [:]
    /// The training goal the user chose for each phase (program quality
    /// 2.1). A phase with no entry trains for sport performance. Read it
    /// through `focus(for:)` or `currentFocus`; write it through `setFocus`.
    var focusByPhase: [SeasonPhase: TrainingGoal] = [:]
    /// Used when no sport is set OR for any sport without a per-sport entry.
    var defaultSeason: SeasonPhase = .maintenance
    /// Target peak date for .eventPrep seasons. Build 78 — before this, .eventPrep
    /// was just a label that fell through to .maintenance in WeeklyShape resolution,
    /// with no actual peak/taper behavior. When set, the planner applies a hard-race
    /// style taper to the week containing this date.
    var peakDate: Date? = nil
    /// Stamped when the user changes their planner season (default or per-sport).
    /// Feeds `weeksInCurrentPhase`, read by the generator, the widget and the
    /// day preview. Nil on installs older than build 103.
    var phaseStartedAt: Date? = nil

    // Schedule / capacity
    //
    // NOTE (Phase 11): availableDays + fixedSportDays were removed from the
    // memory because availability now lives per-week in WeekOverrides. The
    // tolerant decode still consumes legacy keys so build 20-24 saves load
    // without crashing — those values are dropped on the next encode.
    var sessionMinutes: Int = 45
    /// Target lift days per week (planner enforces). 0–7.
    var liftDaysPerWeek: Int = 3

    // Resources / level
    /// Defaults to a full gym rather than bodyweight-only. Under the old
    /// mandatory equipment step every user was forced past this value, so the
    /// conservative default was free. Now that the step is gone, a silent user
    /// LIVES on it — and a bodyweight-only default would quietly hand a gym
    /// member a bodyweight week forever. Defaults have to be most-likely, not
    /// most-conservative, once nothing forces the question.
    var equipment: [Equipment] = [.fullGym]
    var experience: ExperienceLevel = .beginner
    /// Current condition vs experience ceiling. Defaults to .freshStart for
    /// new installs — the LLM coach uses this as a permanent profile fact
    /// to dial early-session conservatism. Build 72+: no deterministic
    /// preset / time window; the coach just reads the signal and reasons.
    var startingState: StartingState = .freshStart
    /// Raw values of the `ProfileField`s the user has explicitly set, as opposed
    /// to the ones still running on their default. See ProfileField.swift — the
    /// gate only asks sport + season now, so everything else ships defaulted and
    /// this is what tells the two apart.
    ///
    /// Stored as raw strings (not `Set<ProfileField>`) so an unknown key written
    /// by a newer build round-trips through an older one instead of failing the
    /// decode. Deliberately NOT in `planInputsHash`.
    var statedFields: Set<String> = []

    // MARK: - Sensitive (health-adjacent)
    //
    // Fields tagged `SENSITIVE` below are health-adjacent: do not log, do not
    // include in crash reports, and do not send to any third-party SDK without
    // an explicit privacy review. See MemoryStore.swift for the full privacy
    // posture. Data-minimization rule: only add one here if a feature actually
    // consumes it (each grows the App Store + GDPR special-category surface).

    /// SENSITIVE. Optional. Onboarding "About" step + generator age clamps.
    var age: Int? = nil
    /// SENSITIVE. Optional. Onboarding "About" step + coach body section.
    var gender: Gender? = nil
    /// SENSITIVE. Body height in whole centimetres. Stored metric; rendered in the
    /// user's preferred unit system (see `usesImperial`). Nil = skipped.
    var heightCm: Int? = nil
    /// SENSITIVE. Body weight in kilograms with one-decimal precision. Stored metric;
    /// rendered per `usesImperial`. Nil = skipped. Mirrors the most recent
    /// entry in `bodyWeightLog` when the log is non-empty — every existing
    /// consumer (strength ratios, generator) keeps reading this single
    /// scalar.
    var weightKg: Double? = nil
    /// SENSITIVE. Append-only body-weight time series (build 103). The most recent entry
    /// is mirrored onto `weightKg` so existing reads keep working. Empty for
    /// installs that haven't logged a weight; the Profile + Progress UI
    /// surfaces an empty state until the first entry lands.
    var bodyWeightLog: [BodyWeightEntry] = []
    /// SENSITIVE. Append-only body-composition time series (build 103). Separate from
    /// `bodyWeightLog` because BF% + lean mass are reported by a different
    /// instrument cadence (monthly DEXA, weekly InBody) than a daily home
    /// scale weight. The planner doesn't read this yet — surfaces are
    /// Profile + Progress for now.
    var bodyCompositionLog: [BodyCompositionEntry] = []
    /// Max-hang finger-strength tests (2026-11), oldest first.
    var maxHangTests: [MaxHangTest] = []
    /// Pre-season ski tests (2026-11), oldest first.
    var skiReadinessTests: [SkiReadinessTest] = []
    /// Display preference for height + weight. Defaults true (US default);
    /// users elsewhere can flip on the Profile screen.
    var usesImperial: Bool = true

    // Free-text guardrails
    var dislikes: [String] = []
    /// Per-exercise affinity score, keyed by exercise name. Positive = the user
    /// asked to see this exercise more often; negative = less often. The
    /// post-workout action sheet's "Recommend more / less" rows bump this via
    /// `MemoryStore.bumpAffinity`. The planner is free to ignore the value
    /// until a future ranking pass consumes it — the capture side just needs
    /// somewhere durable to land.
    var exerciseAffinities: [String: Int] = [:]
    /// Per-exercise count of how many times the user has swapped AWAY from this
    /// exercise (keyed by name). Internal accumulator for the swap-memory
    /// feature: every Nth swap-away (`MemoryStore.swapAwayDemoteThreshold`) drops
    /// the exercise's `exerciseAffinities` score by one. Nothing else reads the
    /// raw counts — the demotion they produce in `exerciseAffinities` is the
    /// durable signal the generator consumes.
    var swapAwayCounts: [String: Int] = [:]
    /// Per-exercise count of how many times the user has ADDED this exercise
    /// to a planned workout (Today editor, day preview sheet), keyed by name.
    /// Internal accumulator: every Nth add (`MemoryStore.addPromoteThreshold`)
    /// raises the exercise's `exerciseAffinities` score by one, which is the
    /// durable signal the generator and pickers read.
    var addCounts: [String: Int] = [:]
    /// A4 — the user's accept / dismiss on each weekly-check-in suggestion
    /// (PatternEngine). A dismissed suggestion stays quiet for 8 weeks; an
    /// accepted one returns only if its evidence rebuilds from newer events.
    /// 26-week window. Not in `planInputsHash`: the ACTION an accept performs
    /// (sessionMinutes, an affinity) is what changes the plan.
    var suggestionDecisions: [SuggestionDecision] = []
    /// Legacy + free-text injury notes ("bad ankle", or pre-build-87 saves that
    /// wrote injury slugs into this list). New structured injuries live in
    /// `userInjuries`; this stays as a fall-through for the keyword-filter path.
    var constraints: [String] = []
    /// Structured per-injury record. Build 87 — replaces the slug-only
    /// `constraints[]` storage for known coach.db injuries. Optional severity /
    /// side / onsetDate flow into the CoachContext snapshot and let the model
    /// reason about laterality and acute-vs-chronic. Plain slug entries (no
    /// extra metadata) migrate over on first decode; legacy slugs left in
    /// constraints[] still feed the contraindication filter via fallback.
    var userInjuries: [UserInjury] = []

    // Append-only history (Phases 11–12 fill these)
    var feedback: [FeedbackEntry] = []
    var soreness: [SorenessEntry] = []
    var weeklyCheckIns: [WeeklyCheckIn] = []
    /// Phase 13e: proactive observations the coach writes on app foreground.
    /// Rolling 30-day window; trimmed on append.
    var coachInsights: [CoachInsight] = []

    // Lifecycle
    var onboardedAt: Date? = nil

    /// User model 3.2: when the arc deload fires, the lifter's main-lift days
    /// serve the test-week routines. Read only on the week's first generate;
    /// the stored `WeekOverrides.arcDeload` choice carries it after that.
    var testWeeksOptIn: Bool = false

    /// The date the planner's phase and week counter are read on, nil for
    /// now. `Planner.generate` sets it to its `today` on its working copy,
    /// so a plan staged for next week reads next week's phase and week
    /// number in the generator (program quality 1.11). Not encoded.
    var planClock: Date? = nil

    // Tolerant decode — every field defaults so future additions don't break older saves.
    init() {}

    enum CodingKeys: String, CodingKey {
        case schemaVersion, sports, primarySport
        case userGoals
        case seasonsBySport, supportPattern, skiDiscipline, defaultSeason, peakDate
        case seasonMonthsBySport, focusByPhase
        case season                               // legacy (build 20-23) — read for migration
        case availableDays, fixedSportDays        // legacy (build 20-24) — read but dropped on encode
        case phaseStartedAt
        case sessionMinutes, liftDaysPerWeek
        case equipment, experience
        case startingState
        case trainingGoal                         // legacy (before program quality 2.1): seeds focusByPhase on decode
        case statedFields
        case age, gender
        case heightCm, weightKg, usesImperial
        case bodyWeightLog, bodyCompositionLog, maxHangTests, skiReadinessTests
        case dislikes, constraints
        case exerciseAffinities, swapAwayCounts, addCounts, suggestionDecisions
        case userInjuries
        case feedback, soreness, weeklyCheckIns
        case coachInsights
        case onboardedAt
        case testWeeksOptIn
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion   = (try? c.decode(Int.self,            forKey: .schemaVersion))   ?? 2
        self.sports          = (try? c.decode([Sport].self,        forKey: .sports))          ?? []
        self.primarySport    =  try? c.decodeIfPresent(Sport.self, forKey: .primarySport)

        // The goal axis (focuses / legacy primaryFocus) is gone — the season
        // engine drives prescription. Old saves still carry those keys; Swift's
        // keyed decoder ignores unknown keys, so they load cleanly with no shim.

        // Season migration: prefer seasonsBySport map + defaultSeason; fall back to legacy
        // single `season` (which becomes both the default and per-primary-sport entry).
        self.seasonsBySport = (try? c.decode([Sport: SeasonPhase].self, forKey: .seasonsBySport)) ?? [:]
        // Pre-primary/support saves never wrote the key → decodeIfPresent nil →
        // single-sport behavior, no migration needed.
        self.supportPattern = (try? c.decodeIfPresent(SupportPattern.self, forKey: .supportPattern)) ?? nil
        self.skiDiscipline = (try? c.decodeIfPresent(SportVariant.self, forKey: .skiDiscipline)) ?? nil
        self.seasonMonthsBySport = (try? c.decode([Sport: SeasonMonths].self, forKey: .seasonMonthsBySport)) ?? [:]
        self.focusByPhase = (try? c.decode([SeasonPhase: TrainingGoal].self, forKey: .focusByPhase)) ?? [:]
        if let ds = try? c.decode(SeasonPhase.self, forKey: .defaultSeason) {
            self.defaultSeason = ds
        } else if let legacySeason = try? c.decode(SeasonPhase.self, forKey: .season) {
            self.defaultSeason = legacySeason
            if let s = self.primarySport, self.seasonsBySport[s] == nil {
                self.seasonsBySport[s] = legacySeason
            }
        } else {
            self.defaultSeason = .maintenance
        }
        self.peakDate = try? c.decodeIfPresent(Date.self, forKey: .peakDate)
        self.phaseStartedAt = try? c.decodeIfPresent(Date.self, forKey: .phaseStartedAt)

        // availableDays + fixedSportDays are intentionally not stored anymore;
        // we don't read them on decode because the runtime no longer has slots
        // for them. The legacy keys remain in CodingKeys so old JSON parses
        // cleanly via try? c.decode (the value is just discarded).
        self.sessionMinutes  = (try? c.decode(Int.self,            forKey: .sessionMinutes))  ?? 45
        self.liftDaysPerWeek = (try? c.decode(Int.self,            forKey: .liftDaysPerWeek)) ?? 3
        // Same fallback as the stored default (see `equipment` above). Cases a
        // newer build wrote are dropped one by one so the known ones survive;
        // a list with nothing known left falls back too.
        let knownEquipment = ((try? c.decode([String].self, forKey: .equipment)) ?? [])
            .compactMap(Equipment.init(rawValue:))
        self.equipment       = knownEquipment.isEmpty ? [.fullGym] : knownEquipment
        self.experience      = (try? c.decode(ExperienceLevel.self, forKey: .experience))     ?? .beginner
        self.startingState   = (try? c.decode(StartingState.self,  forKey: .startingState))   ?? .freshStart
        // The single goal that predates per-phase focus seeds every phase,
        // so a user who picked size keeps size until they change a phase.
        if focusByPhase.isEmpty,
           let legacyGoal = try? c.decode(TrainingGoal.self, forKey: .trainingGoal),
           legacyGoal != .sportPerformance {
            self.focusByPhase = Dictionary(uniqueKeysWithValues: SeasonPhase.allCases.map { ($0, legacyGoal) })
        }
        // Absent for every save written before the gate was cut. Those users
        // answered the full questionnaire, so treat all fields as stated —
        // otherwise they'd be shown assumption chips for values they picked
        // by hand. Migration is one-way and self-healing: a real edit stamps
        // the field again.
        self.statedFields    = (try? c.decodeIfPresent(Set<String>.self, forKey: .statedFields))
            ?? Set(ProfileField.allCases.map(\.rawValue))
        // The goal row predates its stated bookkeeping (build 155): a goal
        // already moved off the default was chosen by hand.
        if focusByPhase.values.contains(where: { $0 != .sportPerformance }) {
            statedFields.insert(ProfileField.goal.rawValue)
        }
        self.age             =  try? c.decodeIfPresent(Int.self,    forKey: .age)
        self.gender          =  try? c.decodeIfPresent(Gender.self, forKey: .gender)
        self.heightCm        =  try? c.decodeIfPresent(Int.self,    forKey: .heightCm)
        self.weightKg        =  try? c.decodeIfPresent(Double.self, forKey: .weightKg)
        self.usesImperial    = (try? c.decode(Bool.self,            forKey: .usesImperial)) ?? true
        self.bodyWeightLog   = (try? c.decode([BodyWeightEntry].self, forKey: .bodyWeightLog)) ?? []
        self.bodyCompositionLog = (try? c.decode([BodyCompositionEntry].self, forKey: .bodyCompositionLog)) ?? []
        self.maxHangTests = (try? c.decodeIfPresent([MaxHangTest].self, forKey: .maxHangTests)) ?? []
        self.skiReadinessTests = (try? c.decodeIfPresent([SkiReadinessTest].self, forKey: .skiReadinessTests)) ?? []
        self.dislikes        = (try? c.decode([String].self,       forKey: .dislikes))        ?? []
        self.constraints     = (try? c.decode([String].self,       forKey: .constraints))     ?? []
        self.exerciseAffinities = (try? c.decode([String: Int].self, forKey: .exerciseAffinities)) ?? [:]
        self.swapAwayCounts  = (try? c.decode([String: Int].self, forKey: .swapAwayCounts)) ?? [:]
        self.addCounts       = (try? c.decode([String: Int].self, forKey: .addCounts)) ?? [:]
        self.suggestionDecisions = (try? c.decode([SuggestionDecision].self, forKey: .suggestionDecisions)) ?? []
        // userInjuries decode + one-shot migration. New saves write the typed
        // list directly. Older saves wrote injury slugs into constraints[]; on
        // first decode any constraints entry whose slug matches a coach.db
        // common_injuries.slug is promoted into a metadata-less UserInjury and
        // pulled out of constraints. Free-text legacy entries stay in
        // constraints[] for the keyword-filter fallback path.
        if let decoded = try? c.decode([UserInjury].self, forKey: .userInjuries) {
            self.userInjuries = decoded
        } else {
            let knownSlugs = Set(CoachDatabase.shared.listInjuries().map(\.slug))
            let migrated = self.constraints.filter { knownSlugs.contains($0) }
            if migrated.isEmpty {
                self.userInjuries = []
            } else {
                self.userInjuries = migrated.map { UserInjury(slug: $0) }
                self.constraints = self.constraints.filter { !knownSlugs.contains($0) }
            }
        }
        self.feedback        = (try? c.decode([FeedbackEntry].self, forKey: .feedback))       ?? []
        self.soreness        = (try? c.decode([SorenessEntry].self, forKey: .soreness))       ?? []
        self.weeklyCheckIns  = (try? c.decode([WeeklyCheckIn].self, forKey: .weeklyCheckIns)) ?? []
        self.coachInsights   = (try? c.decode([CoachInsight].self, forKey: .coachInsights)) ?? []
        self.onboardedAt     =  try? c.decodeIfPresent(Date.self,  forKey: .onboardedAt)
        // Goals: absent on older saves → empty list.
        self.userGoals = (try? c.decode([UserGoal].self, forKey: .userGoals)) ?? []
        self.testWeeksOptIn = (try? c.decode(Bool.self, forKey: .testWeeksOptIn)) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(schemaVersion,   forKey: .schemaVersion)
        try c.encode(sports,          forKey: .sports)
        try c.encodeIfPresent(primarySport, forKey: .primarySport)
        try c.encode(seasonsBySport,  forKey: .seasonsBySport)
        try c.encodeIfPresent(supportPattern, forKey: .supportPattern)
        try c.encodeIfPresent(skiDiscipline, forKey: .skiDiscipline)
        try c.encode(seasonMonthsBySport, forKey: .seasonMonthsBySport)
        try c.encode(focusByPhase,    forKey: .focusByPhase)
        try c.encode(defaultSeason,   forKey: .defaultSeason)
        try c.encodeIfPresent(peakDate, forKey: .peakDate)
        try c.encodeIfPresent(phaseStartedAt, forKey: .phaseStartedAt)
        try c.encode(sessionMinutes,  forKey: .sessionMinutes)
        try c.encode(liftDaysPerWeek, forKey: .liftDaysPerWeek)
        try c.encode(equipment,       forKey: .equipment)
        try c.encode(experience,      forKey: .experience)
        try c.encode(startingState,   forKey: .startingState)
        try c.encode(statedFields,    forKey: .statedFields)
        try c.encodeIfPresent(age,    forKey: .age)
        try c.encodeIfPresent(gender, forKey: .gender)
        try c.encodeIfPresent(heightCm, forKey: .heightCm)
        try c.encodeIfPresent(weightKg, forKey: .weightKg)
        try c.encode(usesImperial, forKey: .usesImperial)
        try c.encode(bodyWeightLog, forKey: .bodyWeightLog)
        try c.encode(bodyCompositionLog, forKey: .bodyCompositionLog)
        try c.encode(userGoals, forKey: .userGoals)
        try c.encode(maxHangTests, forKey: .maxHangTests)
        try c.encode(skiReadinessTests, forKey: .skiReadinessTests)
        try c.encode(dislikes,        forKey: .dislikes)
        try c.encode(constraints,     forKey: .constraints)
        try c.encode(exerciseAffinities, forKey: .exerciseAffinities)
        try c.encode(swapAwayCounts,  forKey: .swapAwayCounts)
        try c.encode(addCounts,       forKey: .addCounts)
        try c.encode(suggestionDecisions, forKey: .suggestionDecisions)
        try c.encode(userInjuries,    forKey: .userInjuries)
        try c.encode(feedback,        forKey: .feedback)
        try c.encode(soreness,        forKey: .soreness)
        try c.encode(weeklyCheckIns,  forKey: .weeklyCheckIns)
        try c.encode(coachInsights,   forKey: .coachInsights)
        try c.encodeIfPresent(onboardedAt, forKey: .onboardedAt)
        try c.encode(testWeeksOptIn,  forKey: .testWeeksOptIn)
    }
}

// MARK: - Convenience accessors

extension TrainingMemory {
    /// A sport's season phase on `date`. With season months set for the
    /// sport, the phase derives from `SeasonTimeline` and the manual
    /// `seasonsBySport` entry is ignored. Without months, the manual entry,
    /// then `defaultSeason`. Nil sport returns `defaultSeason`. The peak date
    /// applies to the primary sport only: it is the planner's event.
    func season(for sport: Sport?, on date: Date = Date(), calendar: Calendar = .current) -> SeasonPhase {
        guard let sport else { return defaultSeason }
        if let months = seasonMonthsBySport[sport] {
            return SeasonTimeline.phase(on: date, months: months,
                                        peakDate: sport == primarySport ? peakDate : nil,
                                        calendar: calendar)
        }
        return seasonsBySport[sport] ?? defaultSeason
    }

    /// Writes or clears a sport's season months. Leaves `seasonsBySport`
    /// alone, so clearing brings the manual phase back. Updates
    /// `phaseStartedAt` as `restampPhaseStart` describes.
    ///
    /// Off- and pre-season store the season opener in `peakDate`; the
    /// timeline reads any `peakDate` as an event. So the first months set on
    /// the primary sport in one of those phases clear the date: the months
    /// now carry the opener. An event prep date stays.
    mutating func setSeasonMonths(_ months: SeasonMonths?, for sport: Sport,
                                  on date: Date = Date(), calendar: Calendar = .current) {
        let before = seasonForPlanner(weekOf: date, calendar: calendar)
        let timelineStart = timelinePhaseStart(weekOf: date, calendar: calendar)
        let isFirstSet = months != nil && seasonMonthsBySport[sport] == nil
        if isFirstSet, sport == primarySport, before == .offSeason || before == .preSeason {
            peakDate = nil
        }
        seasonMonthsBySport[sport] = months
        restampPhaseStart(before: before, timelineStart: timelineStart, on: date, calendar: calendar)
    }

    /// Changes the primary sport. A season opener saved in `peakDate` belongs
    /// to the old primary's manual off- or pre-season; a new primary with
    /// months would read it as an event, so it is cleared. An event prep date
    /// stays. Updates `phaseStartedAt` as `restampPhaseStart` describes. Call
    /// before dropping the old primary's season entries.
    mutating func setPrimarySport(_ sport: Sport?,
                                  on date: Date = Date(), calendar: Calendar = .current) {
        let before = seasonForPlanner(weekOf: date, calendar: calendar)
        let timelineStart = timelinePhaseStart(weekOf: date, calendar: calendar)
        if let old = primarySport, let sport,
           seasonMonthsBySport[old] == nil, seasonMonthsBySport[sport] != nil,
           [.offSeason, .preSeason].contains(season(for: old, on: date, calendar: calendar)) {
            peakDate = nil
        }
        primarySport = sport
        restampPhaseStart(before: before, timelineStart: timelineStart, on: date, calendar: calendar)
    }

    /// The timeline's start of the phase the planner trains in for the week
    /// holding `date`, read at the week start as `weeksInCurrentPhase` does.
    /// Nil when the primary sport has no months.
    private func timelinePhaseStart(weekOf date: Date, calendar: Calendar) -> Date? {
        guard let sport = primarySport, seasonMonthsBySport[sport] != nil else { return nil }
        return currentPhaseStart(on: date.startOfTrainingWeek(calendar: calendar), calendar: calendar)
    }

    /// Keeps `phaseStartedAt` right after an edit to the primary sport or its
    /// months. A changed planner phase starts on `date`. With the phase
    /// unchanged and the months gone, the timeline's start is stored, since
    /// the stamp was not updated while the months were in charge.
    private mutating func restampPhaseStart(before: SeasonPhase, timelineStart: Date?,
                                            on date: Date, calendar: Calendar) {
        if seasonForPlanner(weekOf: date, calendar: calendar) != before {
            phaseStartedAt = date
        } else if let timelineStart, timelinePhaseStart(weekOf: date, calendar: calendar) == nil {
            phaseStartedAt = timelineStart
        }
    }

    /// Takes a sport out of the profile: clears primary when the sport was
    /// primary (reassigning to the first remaining sport), and drops its
    /// season entries.
    mutating func removeSport(_ sport: Sport,
                              on date: Date = Date(), calendar: Calendar = .current) {
        guard let idx = sports.firstIndex(of: sport) else { return }
        sports.remove(at: idx)
        if primarySport == sport {
            setPrimarySport(sports.first, on: date, calendar: calendar)
        }
        // Drop the season too. Planner.applySecondarySportPromotion
        // iterates memory.seasonsBySport with no membership check, so a
        // deselected sport still marked .inSeason kept getting a
        // placeholder day booked into the week forever, and no UI
        // could reach the orphaned entry, since SeasonsEditorSheet only
        // iterates memory.sports. Season months go too, or re-adding the
        // sport would revive months the user cannot see.
        seasonsBySport[sport] = nil
        seasonMonthsBySport[sport] = nil
    }

    /// Season the planner should use to pick a WeeklyShape: the primary
    /// sport's season on the first day of this training week. A mid-week
    /// month-boundary flip takes effect at the next week rollover, the same
    /// day `planInputsHash` moves (program quality 1.7).
    var seasonForPlanner: SeasonPhase {
        seasonForPlanner(weekOf: planClock ?? Date())
    }

    /// The planner's season for the training week holding `date`.
    func seasonForPlanner(weekOf date: Date, calendar: Calendar = .current) -> SeasonPhase {
        season(for: primarySport, on: date.startOfTrainingWeek(calendar: calendar), calendar: calendar)
    }

    /// First day of the current phase. With months set for the primary
    /// sport, the first day of the run of days ending at `date` whose
    /// timeline phase equals the phase on `date` (at most 366 days back).
    /// Otherwise the manual stamp, then `onboardedAt`.
    func currentPhaseStart(on date: Date = Date(), calendar: Calendar = .current) -> Date? {
        guard let sport = primarySport, let months = seasonMonthsBySport[sport] else {
            return phaseStartedAt ?? onboardedAt
        }
        let phaseOn: (Date) -> SeasonPhase = {
            SeasonTimeline.phase(on: $0, months: months, peakDate: self.peakDate, calendar: calendar)
        }
        var start = calendar.startOfDay(for: date)
        let current = phaseOn(start)
        for _ in 0..<366 {
            guard let previous = calendar.date(byAdding: .day, value: -1, to: start),
                  phaseOn(previous) == current else { break }
            start = previous
        }
        return start
    }

    /// 1-indexed training week of the current phase: whole days from
    /// `currentPhaseStart()` to the first day of the training week, by sevens.
    /// Every day of a week gives one answer, so a day rebuilt on its own clock
    /// reads the number the week was built with (generator backlog 4.8). A
    /// phase begun mid-week is in week 1 through the end of the next week.
    /// Returns nil only when no start is known: pre-onboarding state with no
    /// season months.
    var weeksInCurrentPhase: Int? {
        let weekStart = (planClock ?? Date()).startOfTrainingWeek()
        guard let start = currentPhaseStart(on: weekStart) else { return nil }
        let cal = Calendar.current
        // The start's own time of day is dropped: a phase stamped on a Monday
        // afternoon is a full week old the next Monday.
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: start), to: weekStart).day ?? 0
        return max(1, (days / 7) + 1)
    }

    /// The training goal for `phase`: the user's pick, else sport performance.
    func focus(for phase: SeasonPhase) -> TrainingGoal {
        focusByPhase[phase] ?? .sportPerformance
    }

    /// The focus of the phase the planner trains in this week.
    var currentFocus: TrainingGoal {
        focus(for: seasonForPlanner)
    }

    /// Set the focus for one phase. Sport performance clears the entry, so
    /// the map holds only real choices.
    mutating func setFocus(_ goal: TrainingGoal, for phase: SeasonPhase) {
        focusByPhase[phase] = goal == .sportPerformance ? nil : goal
    }

    /// The user's pick from the phase sheet. The Week chip and the setup
    /// checklist track the current phase's focus, so only a pick for that
    /// phase marks the goal as stated.
    mutating func pickFocus(_ goal: TrainingGoal, for phase: SeasonPhase) {
        setFocus(goal, for: phase)
        if phase == seasonForPlanner { markStated(.goal) }
    }

    /// Days until the configured peak date (.eventPrep). Negative when the
    /// peak has passed; nil when no peak is set. The badge uses this to
    /// render "T-21d to peak" instead of just the phase label.
    var daysUntilPeak: Int? {
        guard let peak = peakDate else { return nil }
        return Calendar.current.dateComponents([.day], from: Date(), to: peak).day
    }
}

// MARK: - Body-weight log ↔ scalar reconciliation (build 103)
//
// `weightKg` is the scalar every consumer reads (strength ratios, generator,
// 1RM math). `bodyWeightLog` is the time series that drives the trend. They
// must not drift, but there are three writers (onboarding/About-You set the
// scalar directly; the log sheet appends; HealthKit imports merge). These
// helpers are the single funnel that keeps the pair consistent so no caller
// can null out a legitimately-set weight or mirror a stale value.

extension TrainingMemory {
    /// Most-recent entry by date. The log isn't kept sorted at rest (callers
    /// append without re-sorting), so resolve the newest explicitly rather
    /// than trusting `.last`.
    var latestBodyWeightEntry: BodyWeightEntry? {
        bodyWeightLog.max { $0.date < $1.date }
    }

    /// Append a logged weight and mirror the scalar to whatever is newest.
    /// Single writer for the append+mirror pair so a back-dated entry can't
    /// clobber a newer scalar.
    /// Record a weigh-in, replacing any existing entry for the same calendar
    /// day. The sheet prefills its field from the latest entry and never
    /// clears it, so tapping "Log weight" twice — or once, having just opened
    /// the sheet — appended a duplicate with the identical value and today's
    /// date, putting a flat segment in the trend chart with no confirmation.
    /// One weight per day is also just what a weigh-in log means.
    mutating func recordBodyWeight(_ kg: Double, on date: Date = Date(), note: String? = nil) {
        let cal = Calendar.current
        bodyWeightLog.removeAll { cal.isDate($0.date, inSameDayAs: date) }
        bodyWeightLog.append(BodyWeightEntry(date: date, weightKg: kg, note: note))
        bodyWeightLog.sort { $0.date < $1.date }
        weightKg = latestBodyWeightEntry?.weightKg
    }

    /// Re-mirror the scalar to the log's newest entry. Crucially does NOT
    /// null the scalar when the log is empty — a weight set via onboarding /
    /// About You (which never created a log entry) must survive deleting the
    /// last logged entry. Without this guard, deleting your one logged weight
    /// silently wipes the onboarded bodyweight and the strength-ratios card
    /// disappears.
    mutating func remirrorWeightFromLog() {
        if let newest = latestBodyWeightEntry { weightKg = newest.weightKg }
    }

    /// Seed the log from a scalar set outside it (onboarding / About You, or
    /// any pre–build-103 save). Idempotent: no-op once the log has entries or
    /// when there's no scalar. Anchored to `onboardedAt` so a later HealthKit
    /// import with real sample dates compares correctly against it instead of
    /// blindly overwriting it.
    mutating func backfillBodyWeightLogFromScalar() {
        guard bodyWeightLog.isEmpty, let kg = weightKg else { return }
        bodyWeightLog = [BodyWeightEntry(date: onboardedAt ?? Date(), weightKg: kg, note: nil)]
    }

    /// Reconcile after an external scalar edit (About You writes `weightKg`
    /// directly): if the scalar no longer matches the newest log entry, record
    /// a fresh "today" entry so the trend and the scalar agree. Seeds an empty
    /// log first so the very first edit lands as one point rather than a
    /// divergence. `< 0.05 kg` tolerance treats a re-open with no change as a
    /// no-op (the stored value round-trips through one-decimal display).
    mutating func reconcileScalarIntoLog(on date: Date = Date()) {
        guard let kg = weightKg else { return }
        if bodyWeightLog.isEmpty {
            backfillBodyWeightLogFromScalar()
            return
        }
        if let newest = latestBodyWeightEntry, abs(newest.weightKg - kg) < 0.05 { return }
        bodyWeightLog.append(BodyWeightEntry(date: date, weightKg: kg, note: nil))
    }
}

// MARK: - Sport
//
// Stored as a slug (singleValue String). Catalog lookup at decode time means a
// renamed display label propagates without rewriting old saves. Slugs match
// coach.db `sport_categories.slug` so the planner can join directly.

struct Sport: Codable, Hashable, Identifiable {
    let slug: String
    let name: String
    var id: String { slug }

    init(slug: String, name: String) {
        self.slug = slug
        self.name = name
    }

    /// The name cut at its first " / " or " (", for chrome with one line to
    /// spare: "Skiing / Snowboarding" reads "Skiing" in the Today eyebrow.
    /// A name without either separator is returned whole.
    var shortName: String {
        var s = name
        for sep in [" / ", " ("] {
            if let r = s.range(of: sep) { s = String(s[..<r.lowerBound]) }
        }
        return s.trimmingCharacters(in: .whitespaces)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        self = Sport.resolve(slug: try c.decode(String.self))
    }

    /// Resolve a raw slug (LLM- or coach-supplied) to a catalog Sport,
    /// normalizing legacy underscore slugs (build 20-22 wrote these) to the
    /// hyphenated form coach.db uses. Falls back to a synthetic entry with a
    /// prettified name when the slug matches no catalog row — so an
    /// off-catalog sport (e.g. "mountain-biking") still yields a usable Sport.
    /// Catalog slugs that were renamed to match `sport_categories.slug`. A
    /// saved memory still carrying the old slug maps to the new one here;
    /// without it the old slug would miss the catalog and fall to the
    /// synthetic-Sport branch, which joins nothing in coach.db.
    static let renamedSlugs: [String: String] = [
        // 2026-09-26: onboarding shipped "stand-up-paddleboarding" while the
        // coach.db row is "sup", so SUP matched 0 of its 14 tagged exercises
        // and got the fallback icon.
        "stand-up-paddleboarding": "sup",
    ]

    static func resolve(slug raw: String) -> Sport {
        let dashed = raw.replacingOccurrences(of: "_", with: "-")
        let normalized = renamedSlugs[dashed] ?? dashed
        if let known = catalog.first(where: { $0.slug == normalized }) { return known }
        if let known = catalog.first(where: { $0.slug == raw }) { return known }
        if let known = SportPickerCatalog.sport(slug: normalized) { return known }
        return Sport(slug: normalized, name: raw.replacingOccurrences(of: "_", with: " ")
                                                .replacingOccurrences(of: "-", with: " ")
                                                .capitalized)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(slug)
    }

    /// Display-name override list and the source for non-picker callers
    /// (`WeekDayEventSheets`, `PhaseTrainingApp` seeding, previews). The
    /// onboarding and Profile pickers read `SportPickerCatalog`, which takes
    /// the name from here when the slug is listed and from coach.db otherwise.
    /// Slugs match `coach.db` `sport_categories.slug` exactly so the Planner can
    /// join on it (`SportCatalogSlugTests` fails on any drift). "general-fitness"
    /// is a real row (755) with no sport-relevance tags on purpose: it is the
    /// universal base pool (`AuthoredRoutine.genericBaseSlug`), serving Easy
    /// Strength and Bodyweight Base.
    static let catalog: [Sport] = [
        Sport(slug: "general-fitness",        name: "General Fitness"),
        Sport(slug: "climbing",               name: "Climbing"),
        Sport(slug: "running",                name: "Running"),
        Sport(slug: "cycling",                name: "Cycling"),
        Sport(slug: "mountain-biking",        name: "Mountain Biking"),
        Sport(slug: "swimming",               name: "Swimming"),
        Sport(slug: "tennis",                 name: "Tennis"),
        Sport(slug: "pickleball",             name: "Pickleball"),
        Sport(slug: "soccer",                 name: "Soccer"),
        Sport(slug: "basketball",             name: "Basketball"),
        Sport(slug: "volleyball",             name: "Volleyball"),
        Sport(slug: "golf",                   name: "Golf"),
        Sport(slug: "surfing",                name: "Surfing"),
        Sport(slug: "snow-sports",            name: "Skiing / Snowboarding"),
        Sport(slug: "alpine-skiing",          name: "Alpine Skiing"),
        Sport(slug: "ski-mountaineering",     name: "Ski Mountaineering"),
        Sport(slug: "snowboarding",           name: "Snowboarding"),
        Sport(slug: "mountaineering",         name: "Mountaineering"),
        Sport(slug: "hiking-trekking",        name: "Hiking / Trekking"),
        Sport(slug: "thru-hiking",            name: "Thru-Hiking"),
        Sport(slug: "trail-running",          name: "Trail Running"),
        Sport(slug: "yoga",                   name: "Yoga"),
        Sport(slug: "pilates",                name: "Pilates"),
        Sport(slug: "crossfit",               name: "CrossFit"),
        Sport(slug: "powerlifting",           name: "Powerlifting"),
        Sport(slug: "olympic-weightlifting",  name: "Olympic Weightlifting"),
        Sport(slug: "bodybuilding",           name: "Bodybuilding"),
        Sport(slug: "martial-arts",           name: "Martial Arts"),
        Sport(slug: "bjj",                    name: "Brazilian Jiu-Jitsu"),
        Sport(slug: "boxing",                 name: "Boxing"),
        Sport(slug: "muay-thai",              name: "Muay Thai"),
        Sport(slug: "rowing",                 name: "Rowing"),
        Sport(slug: "paddle-sports",          name: "Paddle Sports"),
        Sport(slug: "sup",                    name: "Stand-Up Paddleboarding"),
        Sport(slug: "obstacle-course-racing", name: "Obstacle Course Racing")
    ]
}

// MARK: - Enums

enum SeasonPhase: String, Codable, CaseIterable, Identifiable {
    case offSeason   = "off_season"
    case preSeason   = "pre_season"
    case inSeason    = "in_season"
    case eventPrep   = "event_prep"
    case maintenance

    var id: String { rawValue }

    var label: String {
        switch self {
        case .offSeason:   return "Off-season"
        case .preSeason:   return "Pre-season"
        case .inSeason:    return "In-season"
        case .eventPrep:   return "Event prep"
        case .maintenance: return "Year-round / maintenance"
        }
    }

    /// Short form for tight chrome (the Today header eyebrow). Identical to
    /// `label` except maintenance, whose full "Year-round / maintenance"
    /// overflows the eyebrow row next to the date.
    var compactLabel: String {
        switch self {
        case .maintenance: return "Maintenance"
        default:           return label
        }
    }

    /// Whether `TrainingMemory.peakDate` means something in this phase. Off-
    /// and pre-season reuse it as the season opener (2026-10-13), so the
    /// Today countdown has a date before event prep. In-season is already
    /// on and maintenance has no season, so neither counts down. The taper
    /// (`Planner.applyPeakDateTaper`) and the mesocycle countdown
    /// (`MesocycleProgression.status`) still read the date only in event
    /// prep, so a pre-season date changes no plan output.
    var countsDownToTarget: Bool {
        switch self {
        case .offSeason, .preSeason, .eventPrep: return true
        case .inSeason, .maintenance:            return false
        }
    }

    /// Editor section label and coach-context key for `peakDate` in this phase.
    var targetDateLabel: String {
        self == .eventPrep ? "Peak date" : "Season starts"
    }
}

enum Weekday: Int, Codable, CaseIterable, Identifiable, Hashable {
    case monday = 1, tuesday, wednesday, thursday, friday, saturday, sunday
    var id: Int { rawValue }
    var short: String {
        switch self {
        case .monday:    return "Mon"
        case .tuesday:   return "Tue"
        case .wednesday: return "Wed"
        case .thursday:  return "Thu"
        case .friday:    return "Fri"
        case .saturday:  return "Sat"
        case .sunday:    return "Sun"
        }
    }
    var letter: String { String(short.prefix(1)) }
}

enum Equipment: String, Codable, CaseIterable, Identifiable {
    case bodyweight     = "none"
    case dumbbells
    case barbell
    case kettlebell
    case bands          = "resistance_band"
    case pullUpBar      = "pull_up_bar"
    case cableMachine   = "cable_machine"
    case bench
    case yogaMat        = "yoga_mat"
    case plyoBox        = "plyo_box"
    case medicineBall   = "medicine_ball"
    case weightVest     = "weight_vest"
    case sandbag
    case fullGym        = "full_gym"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .bodyweight:   return "Bodyweight only"
        case .dumbbells:    return "Dumbbells"
        case .barbell:      return "Barbell + plates"
        case .kettlebell:   return "Kettlebells"
        case .bands:        return "Resistance bands"
        case .pullUpBar:    return "Pull-up bar"
        case .cableMachine: return "Cable machine"
        case .bench:        return "Bench"
        case .yogaMat:      return "Yoga mat"
        case .plyoBox:      return "Plyo box"
        case .medicineBall: return "Medicine ball"
        case .weightVest:   return "Weight vest"
        case .sandbag:      return "Sandbag"
        case .fullGym:      return "Full commercial gym"
        }
    }

    var icon: String {
        switch self {
        case .bodyweight:   return "figure.walk"
        case .dumbbells:    return "dumbbell.fill"
        case .barbell:      return "figure.strengthtraining.traditional"
        case .kettlebell:   return "figure.strengthtraining.functional"
        case .bands:        return "waveform.path"
        case .pullUpBar:    return "minus"
        case .cableMachine: return "rectangle.connected.to.line.below"
        case .bench:        return "rectangle"
        case .yogaMat:      return "rectangle.portrait"
        case .plyoBox:      return "cube"
        case .medicineBall: return "circle.fill"
        case .weightVest:   return "rectangle.compress.vertical"
        case .sandbag:      return "shippingbox.fill"
        case .fullGym:      return "building.2.fill"
        }
    }

    // MARK: - coach.db equipment.slug mapping
    //
    // The DB stores required equipment per exercise in `exercise_equipment`
    // joined to `equipment.slug`. This onboarding enum is coarser — one
    // selection unlocks a SET of DB slugs. The planner + generator filter
    // candidates by checking that every required slug for an exercise lies
    // inside the user's union allow-list.
    //
    // The "always available" set (bodyweight + chair/wall/table) is added
    // regardless of selection so the floor case stays useful. Picking nothing
    // ≠ no workouts; it means STRICTLY bodyweight floor exercises only.

    /// Slugs anyone has, regardless of what they picked. Furniture-grade
    /// "equipment" sits in coach.db's bodyweight category and gates a real
    /// chunk of the floor / chair-step catalog.
    static let bodyweightAlwaysAvailable: Set<String> = [
        "bodyweight", "chair", "wall", "table"
    ]

    /// Slugs unlocked specifically by THIS selection, ON TOP of the
    /// always-available set. `.bodyweight` strictly adds nothing — picking
    /// "bodyweight only" (Profile → Equipment) means no pull-up bar, no bench,
    /// no rings. Users who own those pick the corresponding Equipment case.
    var specificCoachDbSlugs: Set<String> {
        switch self {
        case .bodyweight:   return []
        case .dumbbells:    return ["dumbbells"]
        case .barbell:      return ["barbell", "weight-plates", "squat-rack", "flat-bench"]
        case .kettlebell:   return ["kettlebell"]
        case .bands:        return ["band-light", "band-medium", "band-heavy", "mini-band", "suspension-trainer"]
        case .pullUpBar:    return ["pull-up-bar", "dip-station", "gymnastic-rings", "parallettes"]
        case .cableMachine: return ["cable-machine", "cable-crossover", "lat-pulldown"]
        case .bench:        return ["flat-bench", "adjustable-bench"]
        case .yogaMat:      return ["yoga-mat", "foam-pad", "yoga-block", "yoga-wheel", "stretch-strap"]
        case .plyoBox:      return ["plyo-box"]
        case .medicineBall: return ["medicine-ball", "slam-ball"]
        case .weightVest:   return ["weight-vest"]
        case .sandbag:      return ["sandbag"]
        case .fullGym:      return []  // handled by allowedCoachDbSlugs
        }
    }

    /// Union allow-list for a user's selection. `.fullGym` → empty set, which
    /// the SQL filter treats as "no equipment restriction." Otherwise the
    /// always-available floor is unioned with each picked equipment's
    /// specific slugs.
    static func allowedCoachDbSlugs(_ selection: Set<Equipment>) -> Set<String> {
        if selection.contains(.fullGym) { return [] }
        var result = bodyweightAlwaysAvailable
        for eq in selection { result.formUnion(eq.specificCoachDbSlugs) }
        return result
    }
}

enum ExperienceLevel: String, Codable, CaseIterable, Identifiable {
    case beginner, intermediate, advanced
    var id: String { rawValue }
    var label: String {
        switch self {
        case .beginner:     return "Beginner"
        case .intermediate: return "Intermediate"
        case .advanced:     return "Advanced"
        }
    }
    var subtitle: String {
        switch self {
        case .beginner:     return "New to structured training, or returning after a long break"
        case .intermediate: return "1+ year consistent, comfortable with main lifts"
        case .advanced:     return "Multiple years, push close to true limits"
        }
    }
}

/// Build 72 — current condition, independent of experience ceiling.
/// Drives the calibration-week mechanic: same 7-day baseline window for
/// everyone, but per-state dialed intensity + soreness messaging. An
/// advanced lifter returning from injury is `experience=.advanced +
/// startingState=.returning` — both signals shape programming.
enum StartingState: String, Codable, CaseIterable, Identifiable {
    case freshStart        = "fresh_start"
    case returning         = "returning"
    case currentlyTraining = "currently_training"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .freshStart:        return "Just starting out"
        case .returning:         return "Coming back"
        case .currentlyTraining: return "Actively training"
        }
    }

    var subtitle: String {
        switch self {
        case .freshStart:        return "Never trained, or > 12 months off"
        case .returning:         return "Lifted before but ≥ 3 months off"
        case .currentlyTraining: return "Trained in the last 3 months"
        }
    }
}

enum TrainingGoal: String, Codable, CaseIterable, Identifiable {
    case sportPerformance = "sport_performance"
    case strength
    case size
    case endurance

    var id: String { rawValue }

    var label: String {
        switch self {
        case .sportPerformance: return "Sport performance"
        case .strength:         return "Strength"
        case .size:             return "Muscle size"
        case .endurance:        return "Endurance"
        }
    }

    var subtitle: String {
        switch self {
        case .sportPerformance: return "Your sport and season set the reps"
        case .strength:         return "Heavier, 3-6 reps, long rest"
        case .size:             return "Moderate, 8-12 reps"
        case .endurance:        return "Lighter, 15-20 reps, short rest"
        }
    }
}

enum Gender: String, Codable, CaseIterable, Identifiable {
    case female, male, nonbinary, preferNotToSay = "prefer_not_to_say"
    var id: String { rawValue }
    var label: String {
        switch self {
        case .female:         return "Female"
        case .male:           return "Male"
        case .nonbinary:      return "Non-binary"
        case .preferNotToSay: return "Prefer not to say"
        }
    }
}

// MARK: - Structured injuries

/// One per active injury the user has selected from coach.db's curated list.
/// Slug is the FK to `common_injuries.slug`. Severity, side, onset and notes
/// reach only the coach prompt ("your mild left ACL from 8 weeks ago").
/// `recovering` is the one field the filter reads: while it is on, an exercise
/// that is `contraindicated` for this injury and also `prehab` or `rehab_late`
/// for it is served again (owner decision #6, 2026-12-08).
struct UserInjury: Codable, Hashable, Identifiable {
    var slug: String
    var severity: InjurySeverity? = nil
    var side: InjurySide? = nil
    var onsetDate: Date? = nil
    var notes: String? = nil
    /// Off means acute. Saves written before the field existed decode as off.
    var recovering: Bool = false
    /// Stable across edits: same slug + side = same identity, so editing
    /// severity in-place doesn't break List diffing.
    var id: String { slug + "|" + (side?.rawValue ?? "_") }
}

extension UserInjury {
    private enum CodingKeys: String, CodingKey {
        case slug, severity, side, onsetDate, notes, recovering
    }

    /// Synthesized decoding throws on a missing `recovering` key, and
    /// TrainingMemory decodes the array with `try?`, so one old record would
    /// drop every injury. Each optional field reads with `decodeIfPresent`.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        slug = try c.decode(String.self, forKey: .slug)
        severity = try c.decodeIfPresent(InjurySeverity.self, forKey: .severity)
        side = try c.decodeIfPresent(InjurySide.self, forKey: .side)
        onsetDate = try c.decodeIfPresent(Date.self, forKey: .onsetDate)
        notes = try c.decodeIfPresent(String.self, forKey: .notes)
        recovering = try c.decodeIfPresent(Bool.self, forKey: .recovering) ?? false
    }
}

enum InjurySeverity: String, Codable, CaseIterable, Identifiable {
    case mild, moderate, severe
    var id: String { rawValue }
    var label: String {
        switch self {
        case .mild:     return "Mild"
        case .moderate: return "Moderate"
        case .severe:   return "Severe"
        }
    }
}

enum InjurySide: String, Codable, CaseIterable, Identifiable {
    case left, right, both
    var id: String { rawValue }
    var label: String {
        switch self {
        case .left:  return "Left"
        case .right: return "Right"
        case .both:  return "Both"
        }
    }
    var short: String {
        switch self {
        case .left:  return "L"
        case .right: return "R"
        case .both:  return "Both"
        }
    }
}

// MARK: - Append-only history (stubs; Phases 11–12 extend)

struct FeedbackEntry: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var date: Date
    var sessionId: String?
    /// "too_easy" | "right" | "too_hard" — kept loose for now.
    var difficulty: String?
    var hurtAreas: [String] = []
    var notes: String?

    /// Joints the athlete can flag as hurt, on the post-workout sheet and on
    /// a Pain stop. Each maps to muscle buckets in
    /// `MuscleRecovery.buckets(forHurtArea:)`.
    static let hurtAreaOptions: [String] = [
        "lower back", "knee", "shoulder", "elbow",
        "wrist", "neck", "hip", "ankle",
    ]
}

struct SorenessEntry: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var date: Date
    /// "low" | "normal" | "high"
    var energy: String?
    /// "none" | "mild" | "high"
    var soreness: String?
    var pain: Bool = false
    var areas: [String] = []
    var timeBudget: Int? = nil
    var equipmentChanged: Bool = false
}

struct WeeklyCheckIn: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var weekStart: Date
    var intent: String?
    var lastWeekRating: String?
    var notes: String?

    /// Rolling 26-week window, mirroring the retention every sibling history
    /// array already has (coachInsights trims to 30 days on append,
    /// recentPlanOverrides to 90). `weeklyCheckIns` had NONE — and each record
    /// carries two uncapped TextEditor free-text fields, inside the
    /// TrainingMemory blob that is JSON-encoded into UserDefaults on every
    /// single memory mutation. Unbounded growth there is a write-amplification
    /// problem, not just a storage one.
    static func prune(_ checkIns: [WeeklyCheckIn], now: Date = Date()) -> [WeeklyCheckIn] {
        let cutoff = Calendar.current.date(byAdding: .weekOfYear, value: -26, to: now) ?? .distantPast
        return checkIns.filter { $0.weekStart >= cutoff }
    }
}

// MARK: - Weekday ↔ Date helpers

extension Weekday {
    /// Calendar weekday is 1=Sun..7=Sat. Convert from ISO 1=Mon..7=Sun.
    static func from(date: Date, calendar: Calendar = .current) -> Weekday {
        let ios = calendar.component(.weekday, from: date) // 1=Sun
        // Map Sun(1)->Sun, Mon(2)->Mon ... Sat(7)->Sat
        switch ios {
        case 1: return .sunday
        case 2: return .monday
        case 3: return .tuesday
        case 4: return .wednesday
        case 5: return .thursday
        case 6: return .friday
        case 7: return .saturday
        default: return .monday
        }
    }
}

// MARK: - Ski discipline

extension TrainingMemory {
    /// True when the primary sport is a ski sport (the disciplines apply).
    var skisPrimary: Bool { SportProfile.of(primarySport?.slug).isSki }

    /// The variant the engine plans with: the chosen ski discipline for a ski
    /// primary, else the sport's default. Every generator call site reads this.
    var primaryVariant: SportVariant {
        if skisPrimary, let skiDiscipline { return skiDiscipline }
        return SportSeasonGenerator.defaultVariant(forSport: primarySport?.slug)
    }
}

extension SportVariant {
    static let skiDisciplines: [SportVariant] = [.inbounds, .backcountry, .skimo, .park]

    var disciplineLabel: String {
        switch self {
        case .inbounds: return "Resort"
        case .backcountry: return "Backcountry"
        case .skimo: return "Ski mountaineering"
        case .park: return "Park"
        case .sportRoute: return "Sport"
        case .boulder: return "Bouldering"
        case .tradAlpine: return "Trad / alpine"
        }
    }

    var disciplineSubtitle: String {
        switch self {
        case .inbounds: return "Lifts and groomers. Strength and knee durability lead."
        case .backcountry: return "Skin up, ski down. Adds uphill aerobic work."
        case .skimo: return "Aerobic first, heavy strength capped."
        case .park: return "Jumps and rails. More power and landing work."
        default: return ""
        }
    }
}
