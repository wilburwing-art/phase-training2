import XCTest
@testable import PhaseTraining

/// Each hard check catches a session broken by hand in that one way, and
/// sessions the generator builds today pass them all.
final class SessionValidatorTests: XCTestCase {

    private typealias Validator = SessionValidator

    private func athlete(_ gear: Set<Equipment> = [.fullGym], experience: ExperienceLevel = .intermediate,
                         injured: Set<Int> = [], advancing week: Int = 1) -> AthleteState {
        AthleteState(
            sportSlug: "general-fitness", variant: .inbounds, experience: experience,
            season: .offSeason, availableEquipmentSlugs: Equipment.allowedCoachDbSlugs(gear),
            sessionsPerWeek: 3, targetObjectiveDate: nil, weekNumber: week, recentMovementIDs: [],
            contraindicatedExerciseIDs: injured, flaggedDemands: [],
            profile: DemographicProfile.from(TrainingMemory()))
    }

    private func template(_ id: String) throws -> SessionTemplate {
        try XCTUnwrap(CoachDatabase.shared.sessionTemplate(id: id), id)
    }

    private func id(_ slug: String) throws -> Int {
        try XCTUnwrap(CoachDatabase.shared.slotMovements().first { $0.slug == slug }, slug).exerciseId
    }

    /// Lower A by hand: one vetted movement a slot, the template's own numbers.
    private static let lowerA = ["barbell-back-squat", "dumbbell-romanian-deadlift", "lateral-lunge"]

    private func lowerA(minutes: Int = 75) throws -> Validator.Session {
        let template = try template("lower-a-general")
        let own = Dictionary(uniqueKeysWithValues: try zip(1..., Self.lowerA).map { ($0, try id($1)) })
        let rows = try template.slots.map { slot -> Validator.Row in
            let movement = try own[slot.position]
                ?? XCTUnwrap(CoachDatabase.shared.slotMovements(slot.kind)
                    .first { $0.tier == .accessory && $0.suits(.beginner) }).exerciseId
            return Validator.Row(position: slot.position, exerciseId: movement, sets: slot.sets, reps: slot.reps,
                                 restSeconds: slot.restSeconds, rpe: slot.rpe)
        }
        return Validator.Session(template: template, rows: rows, minutes: minutes)
    }

    private func week(_ others: [Validator.Week.Day] = [.generated([]), .generated([])],
                      press: SlotWeek.PressRule = .none) -> Validator.Week {
        Validator.Week(otherDays: others, emphasis: .general, press: press)
    }

    private func checks(_ session: Validator.Session, _ athlete: AthleteState? = nil,
                        _ week: Validator.Week? = nil) -> Set<Validator.Check> {
        Set(Validator.failures(session, for: athlete ?? self.athlete(), in: week ?? self.week()).map(\.check))
    }

    private func edited(_ position: Int, _ change: (inout Validator.Row) -> Void) throws -> Validator.Session {
        var session = try lowerA()
        change(&session.rows[position - 1])
        return session
    }

    // MARK: - One broken session per check

    func test_handBuiltSession_passes() throws {
        XCTAssertEqual(Validator.failures(try lowerA(), for: athlete(), in: week()), [])
        XCTAssertEqual(Validator.Check.allCases.count, 9)
    }

    func test_1_requiredSlots() throws {
        var empty = try lowerA()
        empty.rows.removeLast()
        XCTAssertEqual(checks(empty), [.requiredSlots])
        let hinge = try id("dumbbell-romanian-deadlift")
        XCTAssertTrue(checks(try edited(1) { $0.exerciseId = hinge }).contains(.requiredSlots))
        // An optional slot may be empty.
        var short = try lowerA()
        short.rows.remove(at: 4)
        XCTAssertEqual(checks(short), [])
        // A fallback kind is vetted for the slot: a squat slot takes a lunge.
        let lunge = try id("bulgarian-split-squat")
        XCTAssertEqual(checks(try edited(1) { $0.exerciseId = lunge }), [])
        // A slot filled twice.
        var doubled = try lowerA()
        doubled.rows.insert(doubled.rows[4], at: 5)
        doubled.rows[5].exerciseId = try XCTUnwrap(CoachDatabase.shared.slotMovements(.calf)
            .first { $0.exerciseId != doubled.rows[4].exerciseId }).exerciseId
        XCTAssertEqual(checks(doubled), [.requiredSlots])
    }

    /// The hinge slot takes a hinge or a glute movement.
    func test_1_requiredSlotAnInjuryRulesOut_mayBeEmpty() throws {
        let kinds: Set<SlotKind> = [.hinge, .glute]
        let hinges = Set(CoachDatabase.shared.slotMovements().filter { kinds.contains($0.kind) }.map(\.exerciseId))
        var session = try lowerA()
        session.rows.removeAll { $0.position == 2 || hinges.contains($0.exerciseId) }
        XCTAssertGreaterThanOrEqual(session.rows.count, 3)
        XCTAssertEqual(checks(session, athlete(injured: hinges)), [])
        XCTAssertEqual(checks(session), [.requiredSlots])
        // One movement the athlete can still do has to be used.
        let left = try id("dumbbell-romanian-deadlift")
        XCTAssertEqual(checks(session, athlete(injured: hinges.subtracting([left]))), [.requiredSlots])
        // Two movements are not a session.
        session.rows.removeAll { ![1, 6].contains($0.position) }
        XCTAssertEqual(session.rows.count, 2)
        XCTAssertEqual(checks(session, athlete(injured: hinges)), [.requiredSlots])
    }

    func test_2_repeats() throws {
        // The hamstring slot falls back to a hinge, so both are vetted.
        let same = try id("dumbbell-romanian-deadlift")
        XCTAssertEqual(checks(try edited(4) { $0.exerciseId = same }), [.repeats])
        let deadlift = try id("conventional-deadlift")
        XCTAssertEqual(checks(try edited(4) { $0.exerciseId = deadlift }), [.repeats])
        // A main hinge as light accessory work is not a second heavy one.
        let light = try id("cable-romanian-deadlift")
        XCTAssertEqual(checks(try edited(4) { $0.exerciseId = light }), [])
    }

    func test_3_order() throws {
        var session = try lowerA()
        session.rows.swapAt(0, 1)
        XCTAssertEqual(checks(session), [.order])
        session = try lowerA()
        session.rows.insert(session.rows.removeLast(), at: 2)
        XCTAssertEqual(checks(session), [.order])
    }

    func test_4_athleteLimits() throws {
        let session = try lowerA()
        XCTAssertEqual(checks(session, athlete(injured: [session.rows[1].exerciseId])), [.athlete])
        var picky = athlete()
        picky.dislikedNameKeywords = ["romanian"]
        XCTAssertEqual(checks(session, picky), [.athlete])
        XCTAssertEqual(checks(session, athlete([.dumbbells])), [.athlete])
        let hard = try XCTUnwrap(CoachDatabase.shared.slotMovements(.singleLeg)
            .first { $0.minExperience == .advanced || $0.minExperience == .intermediate })
        let advanced = try edited(3) { $0.exerciseId = hard.exerciseId }
        XCTAssertEqual(checks(advanced, athlete(experience: hard.minExperience)), [])
        XCTAssertTrue(Validator.failures(advanced, for: athlete(experience: .beginner), in: week())
            .contains { $0.detail == "\(hard.slug): too advanced" })
    }

    func test_5_recovery() throws {
        var sore = athlete()
        sore.blockedBuckets = [MuscleBucket.calves.rawValue]
        XCTAssertEqual(checks(try lowerA(), sore), [.recovery])
        sore.blockedBuckets = [MuscleBucket.biceps.rawValue]
        XCTAssertEqual(checks(try lowerA(), sore), [])
    }

    func test_6_prescription() throws {
        XCTAssertEqual(checks(try edited(5) { $0.sets = 1 }), [.prescription])
        XCTAssertEqual(checks(try edited(5) { $0.sets = 4 }), [])
        XCTAssertEqual(checks(try edited(5) { $0.sets = 5 }), [.prescription])
        XCTAssertEqual(checks(try edited(1) { $0.sets = 5 }), [])
        XCTAssertEqual(checks(try edited(1) { $0.sets = 6 }), [.prescription])
        XCTAssertEqual(checks(try edited(1) { $0.reps = 3...8 }), [.prescription])
        XCTAssertEqual(checks(try edited(1) { $0.restSeconds = 30 }), [.prescription])
        // One set is a normal day's failure and an easy day's floor.
        var easy = try edited(5) { $0.sets = 1 }
        easy.lowEnergy = true
        XCTAssertEqual(checks(easy), [])
        var deload = athlete()
        deload.arc = .deload
        XCTAssertEqual(checks(try edited(5) { $0.sets = 1 }, deload), [])
        easy.rows[4].sets = 0
        XCTAssertEqual(checks(easy), [.prescription])
    }

    func test_7_minutes() throws {
        let need = Int((try template("lower-a-general").estimatedMinutes()).rounded(.up))
        XCTAssertEqual(checks(try lowerA(minutes: need)), [])
        XCTAssertEqual(checks(try lowerA(minutes: need - 1)), [.minutes])
    }

    /// Another day already holds the calves at the 8-set ceiling less one.
    func test_8_weeklySets() throws {
        let calf = try lowerA().rows[4]
        XCTAssertEqual(SetLedger.movement(id: calf.exerciseId).map { SetLedger.credit(of: $0) }, [.calves: 1])
        func other(_ sets: Int) -> Validator.Week.Day {
            var row = calf
            row.sets = sets
            return .generated([row])
        }
        func written(_ sets: Int) -> Validator.Week.Day {
            .written([GeneratedExercise(id: "w", exerciseId: calf.exerciseId, name: "", isCompound: false,
                                        sets: sets, reps: "12", restSeconds: 60, rpe: "8")])
        }
        let session = try lowerA()
        XCTAssertEqual(checks(session, nil, week([other(6), other(0)])), [])
        XCTAssertEqual(checks(session, nil, week([other(7), other(0)])), [.weeklySets])
        // Four lift days scale the ceiling to 10.67.
        XCTAssertEqual(checks(session, nil, week([other(8), other(0), other(0)])), [])
        XCTAssertEqual(checks(session, nil, week([other(9), other(0), other(0)])), [.weeklySets])

        // Written sets can pass it alone. Only sets the day could give fail.
        XCTAssertEqual(checks(session, nil, week([written(12), other(0)])), [])
        XCTAssertEqual(checks(try edited(5) { $0.sets = 3 }, nil, week([written(12), other(0)])), [.weeklySets])

        // A muscle the session does not train is another day's failure.
        var noCalves = session
        noCalves.rows.remove(at: 4)
        XCTAssertEqual(checks(noCalves, nil, week([other(12), other(0)])), [])
    }

    /// A refill for soreness is excused only while a required slot at its
    /// fewest sets still holds the muscle over.
    func test_8_weeklySets_requiredRefill() throws {
        // The hinge slot was refilled with a hip thrust: glutes instead of
        // hamstrings first.
        let session = try lowerA()
        let hinge = try XCTUnwrap(session.rows.first { $0.position == 2 })
        let glutes = { (row: Validator.Row) in
            SetLedger.movement(id: row.exerciseId).map { SetLedger.credit(of: $0)[.glutes] ?? 0 } ?? 0
        }
        let mine = session.rows.reduce(0) { $0 + glutes($1) * Double($1.sets) }
        let ceiling = WeeklySetBands.band(.glutes, .general, experience: .intermediate).upperBound
        let bridge = try id("glute-bridge")
        XCTAssertEqual(SetLedger.movement(id: bridge).map { SetLedger.credit(of: $0)[.glutes] }, 1)
        func others(leaving room: Double) -> Validator.Week {
            let sets = Int(ceiling - mine - room)
            return week([.generated([Validator.Row(position: 1, exerciseId: bridge, sets: sets, reps: 8...10,
                                                   restSeconds: 60, rpe: 8)]), .generated([])])
        }
        func failsGlutes(_ session: Validator.Session, _ week: Validator.Week) -> Bool {
            Validator.failures(session, for: athlete(), in: week)
                .contains { $0.check == .weeklySets && $0.detail.hasPrefix("glutes") }
        }
        XCTAssertFalse(failsGlutes(session, others(leaving: 0)))
        XCTAssertTrue(failsGlutes(session, others(leaving: -1)))

        var refilled = session
        refilled.rested = session.rows
        refilled.rested?[1].exerciseId = try id("barbell-hip-thrust")
        // Over by one with three sets and inside with two: the slot could give.
        XCTAssertEqual(glutes(hinge), 1)
        XCTAssertTrue(failsGlutes(refilled, others(leaving: -1)))
        // Over by two: over even at two sets.
        XCTAssertFalse(failsGlutes(refilled, others(leaving: -2)))
        // Over without the refill: the refill is not the reason.
        XCTAssertTrue(failsGlutes(refilled, others(leaving: -4)))
    }

    func test_9_pushPull() throws {
        let press = try id("barbell-bench-press"), row = try id("barbell-bent-over-row")
        func day(_ push: Int, _ pull: Int) -> Validator.Week.Day {
            .generated([(press, push), (row, pull)].map {
                Validator.Row(position: 1, exerciseId: $0.0, sets: $0.1, reps: 8...10, restSeconds: 60, rpe: 6)
            })
        }
        let session = try lowerA()
        XCTAssertEqual(checks(session, nil, week([day(6, 0), day(0, 0)], press: .atLeast(6))), [])
        XCTAssertEqual(checks(session, nil, week([day(5, 0), day(0, 0)], press: .atLeast(6))), [.pushPull])
        for (push, pull, holds) in [(6, 6, true), (3, 6, true), (7, 6, false), (2, 6, false), (6, 0, true)] {
            XCTAssertEqual(checks(session, nil, week([day(push, pull), day(0, 0)], press: .matchesPulling)),
                           holds ? [] : [.pushPull], "\(push) to \(pull)")
        }
        // Written days that press too much on their own are not this session's
        // failure, unless it presses more than it pulls as well.
        func writtenDay(_ push: Int, _ pull: Int) -> Validator.Week.Day {
            .written([(press, push), (row, pull)].map {
                GeneratedExercise(id: "w\($0.0)", exerciseId: $0.0, name: "", isCompound: true, sets: $0.1,
                                  reps: "8-10", restSeconds: 60, rpe: "6")
            })
        }
        var pressing = session
        var added = session.rows[0]
        (added.exerciseId, added.sets) = (press, 3)
        pressing.rested = [added]
        let over = week([writtenDay(9, 6), day(0, 0)], press: .matchesPulling)
        XCTAssertEqual(checks(session, nil, over), [])
        XCTAssertEqual(checks(pressing, nil, over), [.pushPull])
        // A balanced written day leaves the session to answer for its presses.
        XCTAssertEqual(checks(pressing, nil, week([writtenDay(6, 6), day(0, 0)], press: .matchesPulling)), [.pushPull])
        // Presses lost to a sore day are not the week's failure.
        var sore = session
        var lost = session.rows[0]
        (lost.exerciseId, lost.sets) = (press, 6)
        sore.rested = [lost]
        XCTAssertEqual(checks(sore, nil, week([day(0, 0), day(0, 0)], press: .atLeast(6))), [])
    }

    // MARK: - What the generator builds today

    private func built(_ outcomes: [SlotWeek.Outcome]) throws -> [[SlotSessionFit.Row]] {
        try outcomes.map {
            guard case .built(_, let rows) = $0 else { return try XCTUnwrap(nil, "did not build") }
            return rows
        }
    }

    /// No-sport weeks of 1 to 6 days, then each day again as a deload, on low
    /// energy, at 30 minutes and with each trained muscle sore. Nothing the
    /// generator builds fails a check.
    func test_generatedSessions_passEveryCheck() throws {
        var sessions = 0, unbuilt = 0, bad: [Validator.Check: Int] = [:], lines: [String] = []
        for gear in [Set<Equipment>([.fullGym]), [.dumbbells], [.bands]] {
            for experience in ExperienceLevel.allCases {
                for days in 1...6 {
                    for focus in [TrainingGoal.strength, .size, .sportPerformance] {
                        let state = athlete(gear, experience: experience)
                        let templates = try (0..<days).map {
                            try template(try XCTUnwrap(SplitPlan.templateId(daysPerWeek: days, focus: focus, liftIndex: $0)))
                        }
                        let emphasis = WeeklySetBands.Emphasis(templates[0].objective)
                        let week = templates.map { SlotWeek.Day.generated($0) }
                        let outcomes = SlotWeek.build(week, for: state, minutes: 60, emphasis: emphasis, press: .none)
                        let rested = try built(outcomes)
                        let asRows = rested.map { $0.map(Validator.Row.init) }
                        for day in 0..<days {
                            var others = asRows.map { Validator.Week.Day.generated($0) }
                            others.remove(at: day)
                            let around = Validator.Week(otherDays: others, emphasis: emphasis, press: .none)
                            func check(_ what: String, _ athlete: AthleteState, minutes: Int = 60,
                                       lowEnergy: Bool = false, room: [MuscleBucket: Double] = [:]) {
                                guard case .built(let rows) = SlotSessionDay.build(
                                    templates[day], for: athlete, minutes: minutes, lowEnergy: lowEnergy,
                                    balanced: rested[day], room: room) else { unbuilt += 1; return }
                                sessions += 1
                                let session = Validator.Session(
                                    template: templates[day], rows: rows.map(Validator.Row.init), rested: asRows[day],
                                    minutes: minutes, lowEnergy: lowEnergy)
                                for failure in Validator.failures(session, for: athlete, in: around) {
                                    bad[failure.check, default: 0] += 1
                                    lines.append("\(gear.map(\.rawValue)) \(experience) \(templates[day].id) of \(days)d "
                                        + "\(what): \(failure.check) \(failure.detail)")
                                }
                            }
                            check("rested", state)
                            check("short", state, minutes: 30)
                            check("low energy", state, lowEnergy: true)
                            var deload = state
                            deload.arc = .deload
                            check("deload", deload)
                            let room = SlotWeek.room(on: day, of: week, balanced: outcomes, for: state, emphasis: emphasis)
                            for bucket in MuscleBucket.allCases {
                                var sore = state
                                sore.blockedBuckets = [bucket.rawValue]
                                check("sore \(bucket.rawValue)", sore, room: room)
                            }
                        }
                    }
                }
            }
        }
        print("VALIDATOR \(sessions) sessions, \(unbuilt) unbuilt, failures \(bad)")
        lines.prefix(60).forEach { print("VALIDATOR \($0)") }
        XCTAssertGreaterThan(sessions, 5_000)
        XCTAssertTrue(lines.isEmpty, "\(lines.count) failures: \(lines.prefix(5))")
    }
}
