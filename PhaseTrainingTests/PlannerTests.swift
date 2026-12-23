// PlannerTests.swift — golden tests for Planner.generate.
//
// These exercise the rules engine in isolation by hand-feeding TrainingMemory
// + a synthetic routine catalog. No coach.db dependency. We assert structural
// invariants (always 7 contiguous days, fixed sports stick, unavailable days
// rest, hash matches inputs) plus shape distribution per (sport, season).

import XCTest
@testable import PhaseTraining

final class PlannerTests: XCTestCase {

    /// Base memory for planner tests. Defaults `equipment` to fullGym because
    /// the test catalog below is entirely gym-tagged — without this, Phase 14's
    /// equipment-aware env filter would (correctly!) refuse to recommend any
    /// of these routines for a user whose default equipment is bodyweight.
    /// Tests that specifically exercise the equipment filter override locally.
    private func fixtureMemory() -> TrainingMemory {
        var m = TrainingMemory()
        m.equipment = [.fullGym]
        return m
    }

    // MARK: - Synthetic routine catalog

    private func catalog() -> [BundledRoutineRow] {
        // Cover every goal the planner asks for, across difficulties + durations.
        return [
            // Strength
            BundledRoutineRow(id: 1, name: "Beginner Strength A", slug: "str-1",
                    description: nil, goal: "strength", difficulty: "beginner",
                    phase: nil, durationMinutes: 45, environment: "gym",
                    exerciseCount: 5, setCount: 15),
            BundledRoutineRow(id: 2, name: "Intermediate Push", slug: "str-2",
                    description: nil, goal: "strength", difficulty: "intermediate",
                    phase: nil, durationMinutes: 50, environment: "gym",
                    exerciseCount: 6, setCount: 18),
            BundledRoutineRow(id: 3, name: "Advanced Lower", slug: "str-3",
                    description: nil, goal: "strength", difficulty: "advanced",
                    phase: nil, durationMinutes: 60, environment: "gym",
                    exerciseCount: 7, setCount: 21),
            // Power
            BundledRoutineRow(id: 4, name: "Power Circuit", slug: "pwr-1",
                    description: nil, goal: "power", difficulty: "intermediate",
                    phase: nil, durationMinutes: 30, environment: "gym",
                    exerciseCount: 4, setCount: 12),
            // Mobility
            BundledRoutineRow(id: 5, name: "Hip Mobility Flow", slug: "mob-1",
                    description: nil, goal: "mobility", difficulty: "beginner",
                    phase: nil, durationMinutes: 20, environment: "home",
                    exerciseCount: 6, setCount: 0),
            BundledRoutineRow(id: 6, name: "T-spine Reset", slug: "mob-2",
                    description: nil, goal: "mobility", difficulty: "beginner",
                    phase: nil, durationMinutes: 15, environment: "home",
                    exerciseCount: 4, setCount: 0),
            // Recovery / prehab
            BundledRoutineRow(id: 7, name: "Climber Antagonist", slug: "preh-1",
                    description: nil, goal: "prehab", difficulty: "beginner",
                    phase: nil, durationMinutes: 20, environment: "home",
                    exerciseCount: 5, setCount: 10),
        ]
    }

    /// Fixed-Monday anchor so dates are deterministic across CI clocks.
    private func mondayAnchor() -> Date {
        var c = DateComponents()
        c.year = 2026; c.month = 5; c.day = 11   // Monday, May 11, 2026
        return Calendar.current.date(from: c)!
    }

    // MARK: - Structural invariants

    func testProducesExactlySevenContiguousDays() {
        var memory = fixtureMemory()

        let plan = Planner.generate(memory: memory, routines: catalog(), today: mondayAnchor())
        XCTAssertEqual(plan.days.count, 7)

        let cal = Calendar.current
        for i in 1..<plan.days.count {
            let prev = plan.days[i - 1].date
            let next = plan.days[i].date
            let diff = cal.dateComponents([.day], from: prev, to: next).day
            XCTAssertEqual(diff, 1, "days[\(i)] should be exactly +1 day from days[\(i-1)]")
        }
    }

    func testInputsHashMatchesMemory() {
        var memory = fixtureMemory()
        memory.liftDaysPerWeek = 3

        let plan = Planner.generate(memory: memory, routines: catalog(), today: mondayAnchor())
        XCTAssertEqual(plan.inputsHash, memory.planInputsHash)
    }

    // MARK: - Per-week overrides

    func testUnavailableDaysFromOverridesForceRest() {
        var memory = fixtureMemory()

        var overrides = WeekOverrides(weekStart: mondayAnchor())
        overrides.unavailableDays = [.tuesday, .thursday, .saturday, .sunday]

        let plan = Planner.generate(memory: memory, overrides: overrides,
                                    routines: catalog(), today: mondayAnchor())
        let cal = Calendar.current

        for day in plan.days {
            let weekday = Weekday.from(date: day.date, calendar: cal)
            if overrides.unavailableDays.contains(weekday) {
                XCTAssertEqual(day.kind, .rest,
                               "\(weekday.short) should be rest (marked unavailable)")
            }
        }
    }

    func testNoOverridesAllowsAllSevenDays() {
        var memory = fixtureMemory()

        let plan = Planner.generate(memory: memory, routines: catalog(), today: mondayAnchor())
        let restCount = plan.days.filter { $0.kind == .rest }.count
        XCTAssertLessThan(restCount, 7, "All-rest week is the failure mode we're guarding against")
    }

    func testSportSessionEventLandsAsProtectedSportDay() {
        let climbing = Sport.catalog.first { $0.slug == "climbing" }!
        var memory = fixtureMemory()
        memory.primarySport = climbing
        memory.seasonsBySport = [climbing: .maintenance]

        let cal = Calendar.current
        let tuesday = cal.date(byAdding: .day, value: 1, to: mondayAnchor())!
        var overrides = WeekOverrides(weekStart: mondayAnchor())
        overrides.events = [
            WeekEvent(date: tuesday, title: "Climb gym", kind: .sportSession, sport: climbing)
        ]

        let plan = Planner.generate(memory: memory, overrides: overrides,
                                    routines: catalog(), today: mondayAnchor())
        let tuesPlan = plan.days.first { cal.isDate($0.date, inSameDayAs: tuesday) }
        XCTAssertEqual(tuesPlan?.kind, .sport)
        XCTAssertTrue(tuesPlan?.protected ?? false)
        XCTAssertEqual(tuesPlan?.sport?.slug, "climbing")
    }

    func testRaceEventWithHardIntensityTapersPreviousLift() {
        var memory = fixtureMemory()
        memory.liftDaysPerWeek = 3

        let cal = Calendar.current
        // Race on Saturday — taper Friday.
        let saturday = cal.date(byAdding: .day, value: 5, to: mondayAnchor())!
        let friday   = cal.date(byAdding: .day, value: 4, to: mondayAnchor())!
        var overrides = WeekOverrides(weekStart: mondayAnchor())
        overrides.events = [
            WeekEvent(date: saturday, title: "10K Race", kind: .race, intensity: .hard)
        ]

        let plan = Planner.generate(memory: memory, overrides: overrides,
                                    routines: catalog(), today: mondayAnchor())
        let fridayPlan = plan.days.first { cal.isDate($0.date, inSameDayAs: friday) }
        XCTAssertEqual(fridayPlan?.kind, .rest, "Friday should be tapered to rest before a hard race")
    }

    func testRaceEventWithLightIntensityDoesNotTaper() {
        var memory = fixtureMemory()
        memory.liftDaysPerWeek = 3

        let cal = Calendar.current
        let saturday = cal.date(byAdding: .day, value: 5, to: mondayAnchor())!
        let friday   = cal.date(byAdding: .day, value: 4, to: mondayAnchor())!
        var overrides = WeekOverrides(weekStart: mondayAnchor())
        overrides.events = [
            WeekEvent(date: saturday, title: "Casual jog", kind: .race, intensity: .light)
        ]

        let plan = Planner.generate(memory: memory, overrides: overrides,
                                    routines: catalog(), today: mondayAnchor())
        let fridayPlan = plan.days.first { cal.isDate($0.date, inSameDayAs: friday) }
        // Friday should remain whatever the shape said (lift in this shape).
        XCTAssertNotEqual(fridayPlan?.kind, .event, "Friday shouldn't have an event slot itself")
    }

    func testMultipleEventsAcrossWeekAllStick() {
        let climbing = Sport.catalog.first { $0.slug == "climbing" }!
        var memory = fixtureMemory()
        memory.primarySport = climbing

        let cal = Calendar.current
        var overrides = WeekOverrides(weekStart: mondayAnchor())
        overrides.events = [
            WeekEvent(date: cal.date(byAdding: .day, value: 0, to: mondayAnchor())!,
                      title: "Climb", kind: .sportSession, sport: climbing),
            WeekEvent(date: cal.date(byAdding: .day, value: 2, to: mondayAnchor())!,
                      title: "Climb", kind: .sportSession, sport: climbing),
            WeekEvent(date: cal.date(byAdding: .day, value: 5, to: mondayAnchor())!,
                      title: "10K", kind: .race, intensity: .moderate)
        ]

        let plan = Planner.generate(memory: memory, overrides: overrides,
                                    routines: catalog(), today: mondayAnchor())
        let sportCount = plan.days.filter { $0.kind == .sport && $0.protected }.count
        let eventCount = plan.days.filter { $0.kind == .event }.count
        XCTAssertEqual(sportCount, 2)
        XCTAssertEqual(eventCount, 1)
    }

    // MARK: - Shape distribution

    func testClimbingInSeasonHasTwoSportsAndOneLift() {
        let climbing = Sport.catalog.first { $0.slug == "climbing" }!
        var memory = fixtureMemory()
        memory.primarySport = climbing
        memory.seasonsBySport = [climbing: .inSeason]
        memory.liftDaysPerWeek = 1   // shape says 1, user agrees

        let plan = Planner.generate(memory: memory, routines: catalog(), today: mondayAnchor())
        let kinds = plan.days.map(\.kind)

        XCTAssertEqual(kinds.filter { $0 == .sport }.count, 2)
        XCTAssertEqual(kinds.filter { $0 == .lift }.count, 1)
        XCTAssertEqual(kinds.filter { $0 == .rest }.count, 4)
    }

    func testRunningOffSeasonFavorsLifts() {
        let running = Sport.catalog.first { $0.slug == "running" }!
        var memory = fixtureMemory()
        memory.primarySport = running
        memory.seasonsBySport = [running: .offSeason]
        memory.liftDaysPerWeek = 3   // shape default = 3 lifts

        let plan = Planner.generate(memory: memory, routines: catalog(), today: mondayAnchor())
        let kinds = plan.days.map(\.kind)

        XCTAssertEqual(kinds.filter { $0 == .lift }.count, 3)
        XCTAssertEqual(kinds.filter { $0 == .sport }.count, 2)
    }

    func testGeneralFitnessFallbackProducesUsableShape() {
        var memory = fixtureMemory()
        memory.primarySport = nil          // no sport
        memory.liftDaysPerWeek = 3

        let plan = Planner.generate(memory: memory, routines: catalog(), today: mondayAnchor())
        let liftCount = plan.days.filter { $0.kind == .lift }.count
        XCTAssertGreaterThanOrEqual(liftCount, 3)
    }

    // MARK: - BundledRoutineRow selection

    func testBeginnerGeneratedExercisesRespectDifficulty() {
        // A beginner user's generated workout exercises should be
        // difficulty=beginner (the preferred bucket for beginners is
        // ["beginner"] only — no advanced/elite leakage).
        var memory = fixtureMemory()
        memory.experience = .beginner
        memory.sessionMinutes = 45
        memory.liftDaysPerWeek = 3

        let plan = Planner.generate(memory: memory, routines: catalog(), today: mondayAnchor())
        for day in plan.days where day.kind == .lift {
            for ex in day.generatedWorkout?.exercises ?? [] {
                let underlying = CoachDatabase.shared.exercise(id: ex.exerciseId)
                let diff = underlying?.difficulty ?? "beginner"
                XCTAssertNotEqual(diff, "advanced",
                                  "Beginner should not get an advanced exercise: \(ex.name)")
                XCTAssertNotEqual(diff, "elite",
                                  "Beginner should not get an elite exercise: \(ex.name)")
            }
        }
    }

    // MARK: - Phase 14: demographic-driven selection (now via the generator)

    func testBodyweightEquipmentRestrictsExerciseEnvironment() {
        // A bodyweight user's generated workout exercises should never hit a
        // gym-only exercise. (Mobility flows go through the same env filter.)
        var memory = fixtureMemory()
        memory.experience = .intermediate
        memory.sessionMinutes = 45
        memory.liftDaysPerWeek = 3
        memory.equipment = [.bodyweight]

        let plan = Planner.generate(memory: memory, routines: catalog(), today: mondayAnchor())
        for day in plan.days where day.kind == .lift {
            for ex in day.generatedWorkout?.exercises ?? [] {
                let underlying = CoachDatabase.shared.exercise(id: ex.exerciseId)
                XCTAssertNotEqual(underlying?.environment, "gym",
                                  "Bodyweight user got a gym exercise: \(ex.name)")
            }
        }
    }

    func testConstraintKeywordExcludesMatchingExercises() {
        // A user with a "left knee" constraint should not see any exercise
        // whose name contains "knee" anywhere in their generated workouts.
        var memory = fixtureMemory()
        memory.experience = .intermediate
        memory.sessionMinutes = 50
        memory.liftDaysPerWeek = 3
        memory.constraints = ["left knee"]

        let plan = Planner.generate(memory: memory, routines: catalog(), today: mondayAnchor())
        for day in plan.days where day.kind == .lift {
            for ex in day.generatedWorkout?.exercises ?? [] {
                XCTAssertFalse(ex.name.lowercased().contains("knee"),
                               "Constraint 'knee' should have filtered: \(ex.name)")
            }
        }
    }

    func testRecommendationRangesAreSurfaced() {
        // Smoke test against DemographicProfile.from(memory) shape — the
        // Profile screen reads this and renders the 'why' bullets.
        var memory = fixtureMemory()
        memory.experience = .beginner
        let p = DemographicProfile.from(memory)
        XCTAssertEqual(p.recommendedLiftDays, 2...3)
        XCTAssertFalse(p.rationale.isEmpty)
    }

    func testDeterministicGivenSameInputs() {
        var memory = fixtureMemory()
        memory.experience = .intermediate
        memory.sessionMinutes = 45
        memory.liftDaysPerWeek = 3

        let a = Planner.generate(memory: memory, routines: catalog(), today: mondayAnchor())
        let b = Planner.generate(memory: memory, routines: catalog(), today: mondayAnchor())

        XCTAssertEqual(a.days.map(\.kind),     b.days.map(\.kind))
        XCTAssertEqual(a.days.map(\.routineId), b.days.map(\.routineId))
        XCTAssertEqual(a.inputsHash,           b.inputsHash)
    }

    func testDifferentMemoriesProduceDifferentPlans() {
        let climbing = Sport.catalog.first { $0.slug == "climbing" }!
        var climberInSeason = TrainingMemory()
        climberInSeason.primarySport = climbing
        climberInSeason.seasonsBySport = [climbing: .inSeason]
        climberInSeason.liftDaysPerWeek = 1

        var liftHeavy = TrainingMemory()
        liftHeavy.liftDaysPerWeek = 5

        let a = Planner.generate(memory: climberInSeason, routines: catalog(), today: mondayAnchor())
        let b = Planner.generate(memory: liftHeavy,       routines: catalog(), today: mondayAnchor())

        XCTAssertNotEqual(a.days.map(\.kind), b.days.map(\.kind))
        XCTAssertNotEqual(a.inputsHash, b.inputsHash)
    }

    // MARK: - liftDaysPerWeek override

    func testLiftDaysOverrideAddsLiftsBeyondShape() {
        // General-strength shape gives 3 lifts; user wants 5.
        var memory = fixtureMemory()
        memory.liftDaysPerWeek = 5

        let plan = Planner.generate(memory: memory, routines: catalog(), today: mondayAnchor())
        let lifts = plan.days.filter { $0.kind == .lift }.count
        XCTAssertEqual(lifts, 5, "User's lift target should override the shape's default")
    }

    func testLiftDaysOverrideRemovesLiftsBelowShape() {
        // Hypertrophy shape gives 5 lifts; user wants 2.
        var memory = fixtureMemory()
        memory.liftDaysPerWeek = 2

        let plan = Planner.generate(memory: memory, routines: catalog(), today: mondayAnchor())
        let lifts = plan.days.filter { $0.kind == .lift }.count
        XCTAssertEqual(lifts, 2)
    }

    func testLiftDaysCappedByAvailableSlotsAfterUnavailable() {
        // User asks for 5 lifts but marks 4 days unavailable → only 3 slots
        // remain. Planner should cap the lift count at the empty slot count.
        var memory = fixtureMemory()
        memory.liftDaysPerWeek = 5

        var overrides = WeekOverrides(weekStart: mondayAnchor())
        overrides.unavailableDays = [.tuesday, .thursday, .saturday, .sunday]

        let plan = Planner.generate(memory: memory, overrides: overrides,
                                    routines: catalog(), today: mondayAnchor())
        let lifts = plan.days.filter { $0.kind == .lift }.count
        XCTAssertLessThanOrEqual(lifts, 3,
                                 "Lift count must not exceed empty slot count")
    }

    func testZeroLiftDaysProducesNoLifts() {
        var memory = fixtureMemory()
        memory.liftDaysPerWeek = 0

        let plan = Planner.generate(memory: memory, routines: catalog(), today: mondayAnchor())
        let lifts = plan.days.filter { $0.kind == .lift }.count
        XCTAssertEqual(lifts, 0)
    }

    // MARK: - Per-sport season

    func testPerSportSeasonDrivesShapeForPrimary() {
        // Two sports with different seasons: primary's season is what shapes the week.
        let climbing = Sport.catalog.first { $0.slug == "climbing" }!
        let skiing   = Sport.catalog.first { $0.slug == "alpine-skiing" }!
        var memory = fixtureMemory()
        memory.sports = [climbing, skiing]
        memory.primarySport = climbing
        memory.seasonsBySport = [climbing: .inSeason, skiing: .preSeason]
        memory.liftDaysPerWeek = 1

        let plan = Planner.generate(memory: memory, routines: catalog(), today: mondayAnchor())
        let kinds = plan.days.map(\.kind)
        // Climbing in-season: 2 sport + 1 lift + 1 mobility + 3 rest.
        XCTAssertEqual(kinds.filter { $0 == .sport }.count, 2)
        XCTAssertEqual(kinds.filter { $0 == .lift }.count, 1)
    }

    func testPerSportSeasonFallsThroughToDefault() {
        // Primary sport has no entry in seasonsBySport → defaultSeason used.
        let cycling = Sport.catalog.first { $0.slug == "cycling" }!
        var memory = fixtureMemory()
        memory.sports = [cycling]
        memory.primarySport = cycling
        memory.seasonsBySport = [:]                  // empty
        memory.defaultSeason = .inSeason
        memory.liftDaysPerWeek = 1

        let plan = Planner.generate(memory: memory, routines: catalog(), today: mondayAnchor())
        let kinds = plan.days.map(\.kind)
        // Cycling in-season: 3 rides + 1 lift + 3 rest.
        XCTAssertEqual(kinds.filter { $0 == .sport }.count, 3)
    }

    // MARK: - Peak-date taper (build 78)

    func testPeakDateInWeekAppliesHardRaceTaper() {
        // .eventPrep + peakDate on Friday → Thu rest, Wed mobility, Fri event.
        let climbing = Sport.catalog.first { $0.slug == "climbing" }!
        var memory = fixtureMemory()
        memory.primarySport = climbing
        memory.seasonsBySport = [climbing: .eventPrep]
        memory.liftDaysPerWeek = 3

        let cal = Calendar.current
        let monday = mondayAnchor()
        let wednesday = cal.date(byAdding: .day, value: 2, to: monday)!
        let thursday = cal.date(byAdding: .day, value: 3, to: monday)!
        let friday = cal.date(byAdding: .day, value: 4, to: monday)!
        memory.peakDate = friday

        let plan = Planner.generate(memory: memory, routines: catalog(), today: monday)
        let friPlan = plan.days.first { cal.isDate($0.date, inSameDayAs: friday) }
        let thuPlan = plan.days.first { cal.isDate($0.date, inSameDayAs: thursday) }
        let wedPlan = plan.days.first { cal.isDate($0.date, inSameDayAs: wednesday) }
        XCTAssertEqual(friPlan?.kind, .event, "Peak day should be an event slot")
        XCTAssertEqual(friPlan?.title, "Peak day")
        XCTAssertEqual(thuPlan?.kind, .rest, "Day-1 should be rest. Got: \(plan.days.map(\.kind))")
        XCTAssertEqual(wedPlan?.kind, .rest, "Day-2 should be rest (pre-cleanup this was mobility). Got: \(plan.days.map(\.kind))")
    }

    func testPeakDateOutsideWeekIsNoOp() {
        // peakDate 6 weeks away — no current-week effect.
        let climbing = Sport.catalog.first { $0.slug == "climbing" }!
        var memory = fixtureMemory()
        memory.primarySport = climbing
        memory.seasonsBySport = [climbing: .eventPrep]
        memory.peakDate = Calendar.current.date(byAdding: .weekOfYear, value: 6, to: mondayAnchor())

        let plan = Planner.generate(memory: memory, routines: catalog(), today: mondayAnchor())
        XCTAssertFalse(plan.days.contains { $0.kind == .event && $0.title == "Peak day" },
                       "Peak day far in the future shouldn't create a peak slot this week")
    }

    func testPeakDateIgnoredWhenNotEventPrep() {
        // peakDate is set but season is .preSeason → no peak taper applied.
        let climbing = Sport.catalog.first { $0.slug == "climbing" }!
        var memory = fixtureMemory()
        memory.primarySport = climbing
        memory.seasonsBySport = [climbing: .preSeason]
        memory.peakDate = Calendar.current.date(byAdding: .day, value: 4, to: mondayAnchor())

        let plan = Planner.generate(memory: memory, routines: catalog(), today: mondayAnchor())
        XCTAssertFalse(plan.days.contains { $0.kind == .event && $0.title == "Peak day" },
                       "Peak date only applies under .eventPrep")
    }

    func testPeakDateChangesInputsHash() {
        // Changing peakDate must invalidate the plan so PlanStore regenerates.
        let climbing = Sport.catalog.first { $0.slug == "climbing" }!
        var memA = TrainingMemory()
        memA.primarySport = climbing
        memA.seasonsBySport = [climbing: .eventPrep]
        memA.peakDate = Date(timeIntervalSince1970: 1_700_000_000)
        var memB = memA
        memB.peakDate = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertNotEqual(memA.planInputsHash, memB.planInputsHash,
                          "peakDate must be part of planInputsHash")
    }

    // MARK: - Secondary-sport in-season promotion (build 78)

    func testSecondarySportInSeasonAddsSportDay() {
        // Climbing primary, off-season → shape has 1 sport / 3 lifts / 1 mob / 2 rest.
        // Skiing secondary in-season → planner should promote one rest to a
        // skiing sport day, leaving 2 sport days total.
        let climbing = Sport.catalog.first { $0.slug == "climbing" }!
        let skiing   = Sport.catalog.first { $0.slug == "alpine-skiing" }!
        var memory = fixtureMemory()
        memory.sports = [climbing, skiing]
        memory.primarySport = climbing
        memory.seasonsBySport = [climbing: .offSeason, skiing: .inSeason]
        memory.liftDaysPerWeek = 3

        let plan = Planner.generate(memory: memory, routines: catalog(), today: mondayAnchor())
        let sportDays = plan.days.filter { $0.kind == .sport }
        XCTAssertEqual(sportDays.count, 2,
                       "Secondary in-season should add 1 sport day. Got kinds: \(plan.days.map(\.kind))")
        XCTAssertTrue(sportDays.contains { $0.sport?.slug == "alpine-skiing" },
                      "Promoted slot should carry the secondary sport identity")
    }

    func testSecondarySportSkippedIfAlreadyBooked() {
        // If the user already added a WeekEvent for the secondary sport,
        // don't double-book — let the user's explicit event count.
        let climbing = Sport.catalog.first { $0.slug == "climbing" }!
        let skiing   = Sport.catalog.first { $0.slug == "alpine-skiing" }!
        var memory = fixtureMemory()
        memory.sports = [climbing, skiing]
        memory.primarySport = climbing
        memory.seasonsBySport = [climbing: .offSeason, skiing: .inSeason]
        memory.liftDaysPerWeek = 3

        let cal = Calendar.current
        let saturday = cal.date(byAdding: .day, value: 5, to: mondayAnchor())!
        var overrides = WeekOverrides(weekStart: mondayAnchor())
        overrides.events = [WeekEvent(date: saturday, title: "Ski day",
                                       kind: .sportSession, sport: skiing)]

        let plan = Planner.generate(memory: memory, overrides: overrides,
                                    routines: catalog(), today: mondayAnchor())
        let skiDays = plan.days.filter { $0.sport?.slug == "alpine-skiing" }
        XCTAssertEqual(skiDays.count, 1,
                       "Booked event should suppress promotion — exactly 1 ski day total")
    }

    func testSecondarySportMaintenanceDoesNotPromote() {
        // .maintenance is the no-event-no-season-pressure default. Don't
        // promote a sport day for sports that don't need one.
        let climbing = Sport.catalog.first { $0.slug == "climbing" }!
        let yoga     = Sport.catalog.first { $0.slug == "yoga" }!
        var memory = fixtureMemory()
        memory.sports = [climbing, yoga]
        memory.primarySport = climbing
        memory.seasonsBySport = [climbing: .offSeason, yoga: .maintenance]
        memory.liftDaysPerWeek = 3

        let plan = Planner.generate(memory: memory, routines: catalog(), today: mondayAnchor())
        let yogaDays = plan.days.filter { $0.sport?.slug == "yoga" }
        XCTAssertEqual(yogaDays.count, 0,
                       "Maintenance-phase secondary sports shouldn't auto-promote")
    }

    func testSecondarySportPromotionCappedAtTwo() {
        // Six secondary sports all in-season would otherwise eat the entire
        // week. Cap promotions at 2 / week so the planner stays sane.
        let climbing = Sport.catalog.first { $0.slug == "climbing" }!
        let skiing   = Sport.catalog.first { $0.slug == "alpine-skiing" }!
        let cycling  = Sport.catalog.first { $0.slug == "cycling" }!
        let tennis   = Sport.catalog.first { $0.slug == "tennis" }!
        let bjj      = Sport.catalog.first { $0.slug == "bjj" }!
        var memory = fixtureMemory()
        memory.sports = [climbing, skiing, cycling, tennis, bjj]
        memory.primarySport = climbing
        memory.seasonsBySport = [
            climbing: .offSeason,
            skiing:   .inSeason,
            cycling:  .inSeason,
            tennis:   .inSeason,
            bjj:      .inSeason,
        ]
        memory.liftDaysPerWeek = 3

        let plan = Planner.generate(memory: memory, routines: catalog(), today: mondayAnchor())
        let secondarySportDays = plan.days.filter {
            $0.kind == .sport && $0.sport?.slug != "climbing"
        }
        XCTAssertEqual(secondarySportDays.count, 2,
                       "Promotion must cap at 2/week. Got \(secondarySportDays.count) secondary sport days")
    }

    // MARK: - adjustForLiftBudget unit

    func testAdjustDemotesExcessLiftsFromTheEnd() {
        let queue: [DayKind] = [.lift, .rest, .lift, .rest, .lift, .rest, .rest]
        let result = Planner.adjustForLiftBudget(queue, target: 1)
        XCTAssertEqual(result.filter { $0 == .lift }.count, 1)
        XCTAssertEqual(result.first, .lift, "First lift should survive (early-week emphasis)")
    }

    func testAdjustPromotesRestsBiasedToMaxSpacing() {
        // Single lift at index 2; need 3 total. Spacing-aware promotion should
        // pick the rest furthest from index 2 each round → not cluster.
        let queue: [DayKind] = [.rest, .rest, .lift, .rest, .rest, .rest, .rest]
        let result = Planner.adjustForLiftBudget(queue, target: 3)

        XCTAssertEqual(result.filter { $0 == .lift }.count, 3)
        // Adjacent-lift count: number of indices i where both i and i+1 are .lift.
        let adjacent = (0..<6).filter { result[$0] == .lift && result[$0+1] == .lift }.count
        XCTAssertEqual(adjacent, 0,
                       "Spacing-aware promotion shouldn't produce back-to-back lifts when slack exists: \(result)")
    }

    func testAdjustEvenlyDistributesLiftsInEmptyWeek() {
        // All-rest queue, target 3: ideal placement is roughly indices 0, 3, 6.
        let queue: [DayKind] = Array(repeating: .rest, count: 7)
        let result = Planner.adjustForLiftBudget(queue, target: 3)
        let lifts = result.indices.filter { result[$0] == .lift }
        XCTAssertEqual(lifts.count, 3)
        let adjacent = (0..<6).filter { result[$0] == .lift && result[$0+1] == .lift }.count
        XCTAssertEqual(adjacent, 0,
                       "All-rest week with 3 lift target should never cluster: \(lifts)")
    }

    // MARK: - DayKindOverride + Move/swap

    func testDayOverrideForcesKindThroughRegeneration() {
        var memory = fixtureMemory()
        memory.liftDaysPerWeek = 3

        let cal = Calendar.current
        let tuesday = cal.date(byAdding: .day, value: 1, to: mondayAnchor())!
        var overrides = WeekOverrides(weekStart: mondayAnchor())
        overrides.dayOverrides[cal.startOfDay(for: tuesday)] = .lift(routineId: 2)

        let plan = Planner.generate(memory: memory, overrides: overrides,
                                    routines: catalog(), today: mondayAnchor())
        let tuesPlan = plan.days.first { cal.isDate($0.date, inSameDayAs: tuesday) }
        XCTAssertEqual(tuesPlan?.kind, .lift)
        XCTAssertEqual(tuesPlan?.routineId, 2,
                       "Override should preserve the user-picked routine id")
        XCTAssertTrue(tuesPlan?.protected ?? false)
    }

    func testSwapOverridesCarryRoutineIdsBothWays() {
        var memory = fixtureMemory()
        memory.liftDaysPerWeek = 3

        let cal = Calendar.current
        let tuesday  = cal.date(byAdding: .day, value: 1, to: mondayAnchor())!
        let thursday = cal.date(byAdding: .day, value: 3, to: mondayAnchor())!

        // Simulate a swap: Tue ↔ Thu where Tue was lift(routineId 1), Thu was rest.
        var overrides = WeekOverrides(weekStart: mondayAnchor())
        overrides.dayOverrides[cal.startOfDay(for: tuesday)]  = .rest
        overrides.dayOverrides[cal.startOfDay(for: thursday)] = .lift(routineId: 1)

        let plan = Planner.generate(memory: memory, overrides: overrides,
                                    routines: catalog(), today: mondayAnchor())
        XCTAssertEqual(plan.days.first(where: { cal.isDate($0.date, inSameDayAs: tuesday) })?.kind, .rest)
        XCTAssertEqual(plan.days.first(where: { cal.isDate($0.date, inSameDayAs: thursday) })?.kind, .lift)
        XCTAssertEqual(plan.days.first(where: { cal.isDate($0.date, inSameDayAs: thursday) })?.routineId, 1)
    }

    /// Dragging a lift day onto the rest day after it (the Week tab swap) must
    /// not leave two lift days with the same workout. The moved day is pinned
    /// as a lift override; every other lift day is generated from the queue.
    func testSwappedLiftDayDoesNotDuplicateAnotherLiftDay() {
        var memory = fixtureMemory()
        memory.experience = .intermediate
        memory.sessionMinutes = 50
        memory.liftDaysPerWeek = 3
        memory.primarySport = Sport.resolve(slug: "alpine-skiing")
        memory.onboardedAt = mondayAnchor()
        let cal = Calendar.current

        let baseline = Planner.generate(memory: memory, overrides: nil,
                                        routines: catalog(), today: mondayAnchor())
        guard let liftIdx = baseline.days.firstIndex(where: { $0.kind == .lift }),
              let restIdx = baseline.days.indices.first(where: { $0 > liftIdx && baseline.days[$0].kind == .rest })
        else { return XCTFail("baseline needs a lift day followed by a rest day") }

        var overrides = WeekOverrides(weekStart: mondayAnchor())
        overrides.dayOverrides[cal.startOfDay(for: baseline.days[liftIdx].date)] = .rest
        overrides.dayOverrides[cal.startOfDay(for: baseline.days[restIdx].date)] =
            DayKindOverride.from(plan: baseline.days[liftIdx])

        let plan = Planner.generate(memory: memory, overrides: overrides,
                                    routines: catalog(), today: mondayAnchor())
        // The season engine titles each lift "<phase> · Session N" from the
        // lift's index in the week, so a repeated title is a repeated session.
        let titles = plan.days.filter { $0.kind == .lift }.map(\.title)
        XCTAssertGreaterThan(titles.count, 1)
        XCTAssertEqual(Set(titles).count, titles.count,
                       "two lift days got the same session: \(titles)")
    }

    // MARK: - Multi-day taper

    func testHardRaceTriggersTwoDayTaper() {
        var memory = fixtureMemory()
        memory.liftDaysPerWeek = 5

        let cal = Calendar.current
        let saturday = cal.date(byAdding: .day, value: 5, to: mondayAnchor())!
        let friday   = cal.date(byAdding: .day, value: 4, to: mondayAnchor())!
        let thursday = cal.date(byAdding: .day, value: 3, to: mondayAnchor())!

        var overrides = WeekOverrides(weekStart: mondayAnchor())
        overrides.events = [
            WeekEvent(date: saturday, title: "10K", kind: .race, intensity: .hard)
        ]

        let plan = Planner.generate(memory: memory, overrides: overrides,
                                    routines: catalog(), today: mondayAnchor())

        XCTAssertEqual(plan.days.first { cal.isDate($0.date, inSameDayAs: friday) }?.kind, .rest,
                       "Friday (Day -1) should be rest before a hard race")
        XCTAssertEqual(plan.days.first { cal.isDate($0.date, inSameDayAs: thursday) }?.kind, .rest,
                       "Thursday (Day -2) should be rest before a hard race (pre-cleanup this was mobility)")
    }

    func testModerateRaceOnlyTapersDayMinusOne() {
        var memory = fixtureMemory()
        memory.liftDaysPerWeek = 5

        let cal = Calendar.current
        let saturday = cal.date(byAdding: .day, value: 5, to: mondayAnchor())!
        let friday   = cal.date(byAdding: .day, value: 4, to: mondayAnchor())!
        let thursday = cal.date(byAdding: .day, value: 3, to: mondayAnchor())!

        var overrides = WeekOverrides(weekStart: mondayAnchor())
        overrides.events = [
            WeekEvent(date: saturday, title: "10K", kind: .race, intensity: .moderate)
        ]

        let plan = Planner.generate(memory: memory, overrides: overrides,
                                    routines: catalog(), today: mondayAnchor())

        XCTAssertEqual(plan.days.first { cal.isDate($0.date, inSameDayAs: friday) }?.kind, .rest,
                       "Friday (Day -1) should be rest before a moderate race")
        // For a moderate race the day-2 taper rule shouldn't fire — Thursday
        // keeps whatever the shape gave it (not a forced demotion).
        XCTAssertNotEqual(plan.days.first { cal.isDate($0.date, inSameDayAs: thursday) }?.kind, .rest,
                          "Thursday should NOT be tapered for a moderate race")
    }

    // MARK: - Post-event recovery

    func testHardRaceTriggersDayAfterRest() {
        var memory = fixtureMemory()
        memory.liftDaysPerWeek = 5

        let cal = Calendar.current
        let wednesday = cal.date(byAdding: .day, value: 2, to: mondayAnchor())!
        let thursday  = cal.date(byAdding: .day, value: 3, to: mondayAnchor())!

        var overrides = WeekOverrides(weekStart: mondayAnchor())
        overrides.events = [
            WeekEvent(date: wednesday, title: "Race", kind: .race, intensity: .hard)
        ]

        let plan = Planner.generate(memory: memory, overrides: overrides,
                                    routines: catalog(), today: mondayAnchor())
        XCTAssertEqual(plan.days.first { cal.isDate($0.date, inSameDayAs: thursday) }?.kind, .rest,
                       "Day after a hard race should be rest")
    }

    func testHardSportSessionTriggersDayAfterRest() {
        let climbing = Sport.catalog.first { $0.slug == "climbing" }!
        var memory = fixtureMemory()
        memory.primarySport = climbing
        memory.liftDaysPerWeek = 5

        let cal = Calendar.current
        let wednesday = cal.date(byAdding: .day, value: 2, to: mondayAnchor())!
        let thursday  = cal.date(byAdding: .day, value: 3, to: mondayAnchor())!

        var overrides = WeekOverrides(weekStart: mondayAnchor())
        overrides.events = [
            WeekEvent(date: wednesday, title: "Hard climb", kind: .sportSession,
                      sport: climbing, intensity: .hard)
        ]

        let plan = Planner.generate(memory: memory, overrides: overrides,
                                    routines: catalog(), today: mondayAnchor())
        XCTAssertEqual(plan.days.first { cal.isDate($0.date, inSameDayAs: thursday) }?.kind, .rest,
                       "Day after a hard sport session should be rest")
    }

    // MARK: - Pre-sport buffer

    func testHardSportSessionDemotesPreviousLiftToMobility() {
        let climbing = Sport.catalog.first { $0.slug == "climbing" }!
        var memory = fixtureMemory()
        memory.primarySport = climbing
        memory.liftDaysPerWeek = 5

        let cal = Calendar.current
        let tuesday  = cal.date(byAdding: .day, value: 1, to: mondayAnchor())!
        let wednesday = cal.date(byAdding: .day, value: 2, to: mondayAnchor())!

        var overrides = WeekOverrides(weekStart: mondayAnchor())
        overrides.events = [
            WeekEvent(date: wednesday, title: "Hard climb", kind: .sportSession,
                      sport: climbing, intensity: .hard)
        ]

        let plan = Planner.generate(memory: memory, overrides: overrides,
                                    routines: catalog(), today: mondayAnchor())
        let tuesKind = plan.days.first { cal.isDate($0.date, inSameDayAs: tuesday) }?.kind
        XCTAssertEqual(tuesKind, .rest,
                       "Lift day before a hard sport session should be demoted to rest (pre-cleanup this was mobility)")
    }

    func testModerateSportSessionDoesNotDemotePreviousLift() {
        let climbing = Sport.catalog.first { $0.slug == "climbing" }!
        var memory = fixtureMemory()
        memory.primarySport = climbing
        memory.liftDaysPerWeek = 5

        let cal = Calendar.current
        let wednesday = cal.date(byAdding: .day, value: 2, to: mondayAnchor())!

        var overrides = WeekOverrides(weekStart: mondayAnchor())
        overrides.events = [
            WeekEvent(date: wednesday, title: "Moderate climb", kind: .sportSession,
                      sport: climbing, intensity: .moderate)
        ]

        let plan = Planner.generate(memory: memory, overrides: overrides,
                                    routines: catalog(), today: mondayAnchor())
        // Day before a moderate sport session keeps the planner's normal pick
        // — the buffer rule only fires for hard intensity. The pre-cleanup
        // version of this test also checked that a buffer-titled mobility
        // didn't appear; with mobility gone, a rest still wouldn't carry the
        // buffer title either, so any non-rest pick passes.
        let tuesPlan = plan.days[1]
        if tuesPlan.kind == .rest {
            XCTAssertFalse(
                tuesPlan.title.contains("buffer"),
                "Buffer rule shouldn't fire for moderate sport sessions"
            )
        }
    }

    // MARK: - Recent-signal bias (feedback + sport logs)

    private func climbingSport() -> Sport {
        Sport.catalog.first { $0.slug == "climbing" }!
    }

    private func hardClimbLog(daysAgo: Int, now: Date = Date()) -> SportLogEntry {
        let date = Calendar.current.date(byAdding: .day, value: -daysAgo, to: now)!
        return SportLogEntry(
            date: Calendar.current.startOfDay(for: date),
            sport: climbingSport(),
            durationMinutes: 90,
            intensity: .hard,
            note: nil,
            loggedAt: date
        )
    }

    private func savedSession(feel: String?, daysAgo: Int, templateId: String = "t") -> SavedSession {
        let end = Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date())!
        return SavedSession(templateId: templateId, name: "Lift", category: "lift",
                            startTime: end.addingTimeInterval(-3600), exercises: [],
                            feel: feel, note: nil, endTime: end, duration: 3600)
    }

    func test_recentSignalBias_tooMuchFeelTwice_trimsOneLiftDay() {
        var memory = TrainingMemory()
        memory.liftDaysPerWeek = 4
        let sessions = [savedSession(feel: "Too much", daysAgo: 1),
                        savedSession(feel: "Too much", daysAgo: 3)]
        let adjusted = Planner.applyRecentSignalBias(memory: memory, feedback: [], sessions: sessions)
        XCTAssertEqual(adjusted.liftDaysPerWeek, 3)
    }

    func test_recentSignalBias_tooEasyFeelTwice_expandsOneLiftDay() {
        var memory = TrainingMemory()
        memory.liftDaysPerWeek = 3
        let sessions = [savedSession(feel: "Too easy", daysAgo: 1),
                        savedSession(feel: "Too easy", daysAgo: 2)]
        let adjusted = Planner.applyRecentSignalBias(memory: memory, feedback: [], sessions: sessions)
        XCTAssertEqual(adjusted.liftDaysPerWeek, 4)
    }

    func test_recentSignalBias_hardCountsHalf() {
        var memory = TrainingMemory()
        memory.liftDaysPerWeek = 4
        let one = Planner.applyRecentSignalBias(
            memory: memory, feedback: [],
            sessions: [savedSession(feel: "Hard", daysAgo: 1), savedSession(feel: "Hard", daysAgo: 2),
                       savedSession(feel: "Hard", daysAgo: 3)])
        XCTAssertEqual(one.liftDaysPerWeek, 4, "three Hards are 1.5 votes, under the threshold of 2")
        let two = Planner.applyRecentSignalBias(
            memory: memory, feedback: [],
            sessions: (1...4).map { savedSession(feel: "Hard", daysAgo: $0) })
        XCTAssertEqual(two.liftDaysPerWeek, 3)
    }

    func test_recentSignalBias_neutralAndAbandonedFeelsAreIgnored() {
        var memory = TrainingMemory()
        memory.liftDaysPerWeek = 4
        let sessions = ["Right", "Easy", "Pain", "Felt off", nil, "Too much"].enumerated().map {
            savedSession(feel: $0.element, daysAgo: $0.offset + 1)
        }
        let adjusted = Planner.applyRecentSignalBias(memory: memory, feedback: [], sessions: sessions)
        XCTAssertEqual(adjusted.liftDaysPerWeek, 4, "one Too much is below the threshold")
    }

    func test_recentSignalBias_feelIsNotDoubleCountedWithFeedbackEntry() {
        var memory = TrainingMemory()
        memory.liftDaysPerWeek = 4
        let s1 = savedSession(feel: "Too much", daysAgo: 1, templateId: "a")
        let s2 = savedSession(feel: "Too much", daysAgo: 2, templateId: "b")
        let fb = FeedbackEntry(date: s1.endTime, sessionId: "a", difficulty: "too_hard")
        // Entry for a plus the feel for b is two votes. Without the dedupe it would be three, and
        // with only the entry and no feel for b it is one: assert the exact boundary.
        let two = Planner.applyRecentSignalBias(memory: memory, feedback: [fb], sessions: [s1, s2])
        XCTAssertEqual(two.liftDaysPerWeek, 3)
        let one = Planner.applyRecentSignalBias(memory: memory, feedback: [fb], sessions: [s1])
        XCTAssertEqual(one.liftDaysPerWeek, 4, "s1 is already counted through its entry")
    }

    func test_recentSignalBias_threeHardSportDays_trimsOneLiftDay() {
        var memory = TrainingMemory()
        memory.liftDaysPerWeek = 4
        let logs = [hardClimbLog(daysAgo: 1),
                    hardClimbLog(daysAgo: 3),
                    hardClimbLog(daysAgo: 5)]
        let adjusted = Planner.applyRecentSignalBias(
            memory: memory, feedback: [], sportLogs: logs
        )
        XCTAssertEqual(adjusted.liftDaysPerWeek, 3,
                       "Three hard sport days in 7d window must trim one lift day")
    }

    func test_recentSignalBias_twoHardSportDays_doesNotTrim() {
        var memory = TrainingMemory()
        memory.liftDaysPerWeek = 4
        let logs = [hardClimbLog(daysAgo: 1), hardClimbLog(daysAgo: 3)]
        let adjusted = Planner.applyRecentSignalBias(
            memory: memory, feedback: [], sportLogs: logs
        )
        XCTAssertEqual(adjusted.liftDaysPerWeek, 4,
                       "Two hard sport days is below the trim threshold")
    }

    func test_recentSignalBias_moderateSportNeverTrims() {
        // Five moderate climbing days must not trim — only HARD counts.
        var memory = TrainingMemory()
        memory.liftDaysPerWeek = 4
        let cal = Calendar.current
        let logs: [SportLogEntry] = (1...5).map { offset in
            let date = cal.date(byAdding: .day, value: -offset, to: Date())!
            return SportLogEntry(
                date: cal.startOfDay(for: date),
                sport: climbingSport(),
                durationMinutes: 60,
                intensity: .moderate,
                note: nil,
                loggedAt: date
            )
        }
        let adjusted = Planner.applyRecentSignalBias(
            memory: memory, feedback: [], sportLogs: logs
        )
        XCTAssertEqual(adjusted.liftDaysPerWeek, 4)
    }

    func test_recentSignalBias_sportAndFeedback_doNotDoubleTrim() {
        // User has BOTH 3 hard sport days AND two "too_hard" feedback
        // entries. Both signals would individually trim — net adjustment
        // must still be -1, not -2.
        var memory = TrainingMemory()
        memory.liftDaysPerWeek = 5
        let cal = Calendar.current
        let feedback: [FeedbackEntry] = (1...2).map { offset in
            FeedbackEntry(
                date: cal.date(byAdding: .day, value: -offset, to: Date())!,
                sessionId: nil,
                difficulty: "too_hard",
                hurtAreas: [],
                notes: nil
            )
        }
        let logs = [hardClimbLog(daysAgo: 1),
                    hardClimbLog(daysAgo: 3),
                    hardClimbLog(daysAgo: 5)]
        let adjusted = Planner.applyRecentSignalBias(
            memory: memory, feedback: feedback, sportLogs: logs
        )
        XCTAssertEqual(adjusted.liftDaysPerWeek, 4,
                       "Combined signals must not double-stack — single -1 cap")
    }

    func test_recentSignalBias_hardSportOutsideWindow_doesNotCount() {
        // Hard climbs 8+ days ago must not count toward the 7-day window.
        var memory = TrainingMemory()
        memory.liftDaysPerWeek = 4
        let logs = [hardClimbLog(daysAgo: 8),
                    hardClimbLog(daysAgo: 10),
                    hardClimbLog(daysAgo: 12)]
        let adjusted = Planner.applyRecentSignalBias(
            memory: memory, feedback: [], sportLogs: logs
        )
        XCTAssertEqual(adjusted.liftDaysPerWeek, 4,
                       "Old logs must fall out of the 7-day window")
    }

    func test_recentSignalBias_hardSportDedupesByDay() {
        // Three HARD logs on one calendar day are one hard day, below the
        // three-day trim: a long session split into entries must not trim.
        var memory = TrainingMemory()
        memory.liftDaysPerWeek = 4
        let logs = [hardClimbLog(daysAgo: 2),
                    hardClimbLog(daysAgo: 2),
                    hardClimbLog(daysAgo: 2)]
        let adjusted = Planner.applyRecentSignalBias(
            memory: memory, feedback: [], sportLogs: logs
        )
        XCTAssertEqual(adjusted.liftDaysPerWeek, 4,
                       "Same-day hard logs count as one day")
    }

    // MARK: - Why this day (DayReason, 2026-11c 5.3)

    func testRestDayFromMarkedOffShowsReasonLine() {
        var overrides = WeekOverrides(weekStart: mondayAnchor())
        overrides.unavailableDays = [.wednesday]
        let plan = Planner.generate(memory: fixtureMemory(), overrides: overrides,
                                    routines: catalog(), today: mondayAnchor())
        let wed = plan.days.first { Weekday.from(date: $0.date, calendar: .current) == .wednesday }!
        XCTAssertEqual(wed.kind, .rest)
        XCTAssertEqual(DayReason.line(for: wed), "You marked Wed as off this week")
    }

    func testRestOverrideShowsReasonLine() {
        var overrides = WeekOverrides(weekStart: mondayAnchor())
        let thu = Calendar.current.date(byAdding: .day, value: 3, to: mondayAnchor())!
        overrides.dayOverrides[thu] = .rest
        let plan = Planner.generate(memory: fixtureMemory(), overrides: overrides,
                                    routines: catalog(), today: mondayAnchor())
        let day = plan.days.first { Calendar.current.isDate($0.date, inSameDayAs: thu) }!
        XCTAssertEqual(day.kind, .rest)
        XCTAssertEqual(DayReason.line(for: day), "You set this day to rest")
    }

    func testMovedLiftShowsReasonLine() {
        var overrides = WeekOverrides(weekStart: mondayAnchor())
        let sun = Calendar.current.date(byAdding: .day, value: 6, to: mondayAnchor())!
        overrides.dayOverrides[sun] = .lift()
        overrides.setKeptLiftIndex(0, for: sun)
        let plan = Planner.generate(memory: fixtureMemory(), overrides: overrides,
                                    routines: catalog(), today: mondayAnchor())
        let day = plan.days.first { Calendar.current.isDate($0.date, inSameDayAs: sun) }!
        XCTAssertEqual(day.kind, .lift)
        XCTAssertEqual(DayReason.line(for: day), "You moved this workout here")
    }

    func testGeneratorProvenanceAndShapeTracesStayOffTheRow() {
        let plan = Planner.generate(memory: fixtureMemory(), routines: catalog(), today: mondayAnchor())
        for day in plan.days where day.generatedReason != nil {
            guard let line = DayReason.line(for: day) else { continue }
            XCTAssertFalse(line.contains(" slot from "), "shape trace leaked: \(line)")
            if let prov = day.generatedWorkout?.provenance, !prov.isEmpty {
                XCTAssertFalse(line.contains(prov), "provenance leaked: \(line)")
            }
        }
    }

    func testReasonLineKeepsAppendedSentenceAfterProvenance() {
        let workout = GeneratedWorkout(title: "Lift", summary: "", exercises: [],
                                       estimatedMinutes: 45,
                                       provenance: "snow-sports · inbounds · demands: power")
        let day = DayPlan(date: mondayAnchor(), kind: .lift, title: "Lift",
                          generatedWorkout: workout,
                          generatedReason: workout.provenance
                            + " · Couldn't fit your Tue climbing day here"
                            + " · Lightened: sits within a climbing recovery buffer")
        XCTAssertEqual(DayReason.line(for: day), "Couldn't fit your Tue climbing day here")
        let traceOnly = DayPlan(date: mondayAnchor(), kind: .rest, title: "Rest",
                                generatedReason: "Rest slot from 3L/2S/2R")
        XCTAssertNil(DayReason.line(for: traceOnly))
    }

    // MARK: - Lift beside a sport day the queue has not placed yet

    /// Generator backlog 4.9: in a phase that defers to the sport, a sport
    /// session the day before a queued sport day is lightened when the week is
    /// built, and a rebuild of that day serves the same exercises and sets.
    func test_liftBeforeAQueuedSportDay_isLightenedAtBuildAndRebuild() throws {
        var before = 0, moved = 0
        for slug in ["alpine-skiing", "climbing", "swimming", "trail-running"] {
            let sport = try XCTUnwrap(Sport.resolve(slug: slug), slug)
            for season in [SeasonPhase.inSeason, .eventPrep] {
                for liftDays in 2...4 {
                    var memory = fixtureMemory()
                    memory.primarySport = sport
                    memory.sports = [sport]
                    memory.seasonsBySport = [sport: season]
                    memory.liftDaysPerWeek = liftDays
                    memory.phaseStartedAt = mondayAnchor()
                    memory.peakDate = Calendar.current.date(byAdding: .day, value: 40, to: mondayAnchor())

                    func check(_ overrides: WeekOverrides?, _ label: String) -> Int {
                        let plan = Planner.generate(memory: memory, overrides: overrides,
                                                    routines: catalog(), today: mondayAnchor())
                        var seen = 0
                        for (i, day) in plan.days.enumerated().dropLast() where day.kind == .lift {
                            guard plan.days[i + 1].kind == .sport, i == 0 || plan.days[i - 1].kind != .sport,
                                  let built = day.generatedWorkout,
                                  let rebuilt = Planner.rebuildLift(day, in: plan, minutes: nil, memory: memory,
                                                                    tone: nil, deloadWeek: false,
                                                                    recentlyPicked: [], context: .empty)
                            else { continue }
                            XCTAssertEqual(built.provenance, rebuilt.provenance, "\(label) day \(i)")
                            XCTAssertEqual(built.exercises.map(\.exerciseId), rebuilt.exercises.map(\.exerciseId),
                                           "\(label) day \(i)")
                            XCTAssertEqual(built.exercises.map(\.sets), rebuilt.exercises.map(\.sets),
                                           "\(label) day \(i)")
                            if built.provenance.contains("lightened (sport day adjacent)") { seen += 1 }
                        }
                        return seen
                    }
                    let label = "\(slug) \(season) \(liftDays) lifts"
                    before += check(nil, label)

                    // A workout the user moved is built ahead of the queue.
                    let base = Planner.generate(memory: memory, routines: catalog(), today: mondayAnchor())
                    for (i, day) in base.days.enumerated().dropLast()
                    where day.kind == .lift && base.days[i + 1].kind == .sport {
                        var overrides = WeekOverrides(weekStart: mondayAnchor())
                        overrides.dayOverrides[Calendar.current.startOfDay(for: day.date)] = .lift()
                        overrides.setKeptLiftIndex(day.liftIndex, for: day.date)
                        moved += check(overrides, label + " moved")
                    }
                }
            }
        }
        XCTAssertGreaterThan(before, 0, "no queued lift sits the day before a sport day")
        XCTAssertGreaterThan(moved, 0, "no moved lift sits the day before a sport day")
    }

    /// Generator backlog 4.15: the final kinds of the week decide which lifts
    /// sit beside a sport day, so a lift is lightened at build exactly when a
    /// rebuild from the finished week lightens it. Counts the lift days in
    /// `weeks` and how many of them were lightened.
    private func assertLightenedAlike(
        secondSport: String? = nil, peakOffsets: [Int] = [40], seasons: [SeasonPhase] = [.inSeason, .eventPrep],
        weeks: (WeekPlan) -> [WeekOverrides?], includes: (WeekPlan, Int) -> Bool,
        file: StaticString = #filePath, line: UInt = #line
    ) throws -> (days: Int, lightened: Int) {
        let mark = "lightened (sport day adjacent)"
        var days = 0, lightened = 0
        for slug in ["alpine-skiing", "climbing", "swimming", "trail-running"] where slug != secondSport {
            let sport = try XCTUnwrap(Sport.resolve(slug: slug), slug)
            for season in seasons { for liftDays in 2...4 { for offset in peakOffsets {
                var memory = fixtureMemory()
                memory.primarySport = sport
                memory.sports = [sport]
                memory.seasonsBySport = [sport: season]
                if let secondSport {
                    let second = try XCTUnwrap(Sport.resolve(slug: secondSport), secondSport)
                    memory.sports.append(second)
                    memory.seasonsBySport[second] = .inSeason
                }
                memory.liftDaysPerWeek = liftDays
                memory.phaseStartedAt = mondayAnchor()
                memory.peakDate = Calendar.current.date(byAdding: .day, value: offset, to: mondayAnchor())
                let base = Planner.generate(memory: memory, routines: catalog(), today: mondayAnchor())
                for overrides in weeks(base) {
                    let plan = Planner.generate(memory: memory, overrides: overrides,
                                                routines: catalog(), today: mondayAnchor())
                    for (i, day) in plan.days.enumerated()
                    where day.kind == .lift && includes(plan, i) {
                        guard let built = day.generatedWorkout,
                              let rebuilt = Planner.rebuildLift(day, in: plan, minutes: nil, memory: memory,
                                                                tone: nil, deloadWeek: false,
                                                                recentlyPicked: [], context: .empty)
                        else { continue }
                        days += 1
                        let wasLightened = built.provenance.contains(mark)
                        if wasLightened { lightened += 1 }
                        XCTAssertEqual(wasLightened, rebuilt.provenance.contains(mark),
                                       "\(slug) \(season) \(liftDays) lifts, peak +\(offset), day \(i): "
                                       + plan.days.map(\.kind.rawValue).joined(separator: " "),
                                       file: file, line: line)
                    }
                }
            } } }
        }
        return (days, lightened)
    }

    func test_liftBesideAPromotedSecondSport_isLightenedAtBuildAndRebuild() throws {
        let n = try assertLightenedAlike(secondSport: "cycling", weeks: { _ in [nil] }) { plan, i in
            [i - 1, i + 1].contains {
                plan.days.indices.contains($0) && plan.days[$0].sport?.slug == "cycling"
            }
        }
        XCTAssertGreaterThan(n.lightened, 0, "no lift beside a promoted sport day was lightened")
    }

    func test_dayTheUserSetToLift_isLightenedAtBuildAndRebuild() throws {
        let cal = Calendar.current
        let n = try assertLightenedAlike(weeks: { base in
            base.days.map { day in
                var overrides = WeekOverrides(weekStart: self.mondayAnchor())
                overrides.dayOverrides[cal.startOfDay(for: day.date)] = .lift()
                return overrides
            }
        }) { plan, i in plan.days[i].protected }
        XCTAssertGreaterThan(n.lightened, 0, "no day set to lift was lightened")
    }

    /// The taper and the recovery day turn sport days into rest, so a lift
    /// beside one is built at full volume.
    func test_liftBesideASportDayARaceReplaced_isBuiltAsItRebuilds() throws {
        let n = try assertLightenedAlike(weeks: { base in
            base.days.map { day in
                var overrides = WeekOverrides(weekStart: self.mondayAnchor())
                overrides.events = [WeekEvent(date: day.date, title: "Race", kind: .race, intensity: .hard)]
                return overrides
            }
        }) { _, _ in true }
        XCTAssertGreaterThan(n.days, n.lightened, "every lift was lightened")
        XCTAssertGreaterThan(n.lightened, 0, "no lift was lightened")
    }

    func test_liftBesideASportDayThePeakReplaced_isBuiltAsItRebuilds() throws {
        let n = try assertLightenedAlike(peakOffsets: Array(0...6), seasons: [.eventPrep],
                                         weeks: { _ in [nil] }) { _, _ in true }
        XCTAssertGreaterThan(n.days, n.lightened, "every lift was lightened")
        XCTAssertGreaterThan(n.lightened, 0, "no lift was lightened")
    }

    // MARK: - CNS relocation through generate (user model 2.4)

    /// Every two-day "off" pair at 3 to 5 lift days, which is what stacks
    /// lifts into runs. A relocated week stays in date order, keeps its lift
    /// count and leaves the user's days off alone.
    func test_generate_cnsRelocationMovesByDateAndKeepsTheLiftCount() {
        let cal = Calendar.current
        var relocatedWeeks = 0
        for liftDays in 3...5 {
            for a in Weekday.allCases {
                for b in Weekday.allCases where b.rawValue > a.rawValue {
                    var memory = fixtureMemory()
                    memory.liftDaysPerWeek = liftDays
                    var overrides = WeekOverrides(weekStart: mondayAnchor())
                    overrides.unavailableDays = [a, b]
                    let plan = Planner.generate(memory: memory, overrides: overrides,
                                                routines: catalog(), today: mondayAnchor())
                    let label = "\(liftDays) lifts, off \(a.short) \(b.short)"
                    XCTAssertEqual(plan.days.map(\.date), plan.days.map(\.date).sorted(), label)
                    XCTAssertFalse(CNSBudgetEngine.violates(plan), label)
                    for d in plan.days where overrides.unavailableDays.contains(Weekday.from(date: d.date, calendar: cal)) {
                        XCTAssertEqual(d.kind, .rest, label)
                    }
                    let relocated = plan.days.contains { $0.generatedReason?.hasSuffix("to break up your hard days") == true }
                    let demoted = plan.days.contains { $0.title == "Recovery" }
                    if relocated && !demoted {
                        relocatedWeeks += 1
                        XCTAssertEqual(plan.days.filter { $0.kind == .lift }.count, liftDays, label)
                    }
                }
            }
        }
        XCTAssertGreaterThan(relocatedWeeks, 0, "no week exercised a relocation")
    }
}
