import XCTest
@testable import PhaseTraining

final class WeeklySetBandsTests: XCTestCase {

    private typealias Bands = WeeklySetBands

    func test_intermediateSize_matchesTheOwnersRanges() {
        let expected: [MuscleBucket: ClosedRange<Double>] = [
            .chest: 8...14, .back: 10...16, .quads: 8...14, .hamstrings: 6...12, .shoulders: 6...12,
            .biceps: 4...10, .triceps: 4...10, .calves: 4...10,
            .glutes: 6...16,  // ceiling raised from 12, see WeeklySetBands.swift
        ]
        for (bucket, range) in expected {
            XCTAssertEqual(Bands.band(bucket, .size, experience: .intermediate), range, bucket.rawValue)
        }
    }

    func test_beginnerStrength_isTheMediumGroup() {
        for bucket in [MuscleBucket.chest, .quads, .hamstrings, .shoulders] {
            XCTAssertEqual(Bands.band(bucket, .strength, experience: .beginner), 5...9, bucket.rawValue)
        }
    }

    func test_bandsRiseWithExperience() {
        for emphasis in Bands.Emphasis.allCases {
            for bucket in MuscleBucket.allCases {
                let bands = [ExperienceLevel.beginner, .intermediate, .advanced]
                    .map { Bands.band(bucket, emphasis, experience: $0) }
                for (lower, higher) in zip(bands, bands.dropFirst()) {
                    XCTAssertLessThanOrEqual(lower.lowerBound, higher.lowerBound, "\(emphasis) \(bucket)")
                    XCTAssertLessThan(lower.upperBound, higher.upperBound, "\(emphasis) \(bucket)")
                }
            }
        }
    }

    func test_sizeIsNeverUnderStrengthOrGeneral() {
        for experience in ExperienceLevel.allCases {
            for bucket in MuscleBucket.allCases {
                let size = Bands.band(bucket, .size, experience: experience)
                for other in [Bands.Emphasis.strength, .general] {
                    let band = Bands.band(bucket, other, experience: experience)
                    XCTAssertGreaterThanOrEqual(size.lowerBound, band.lowerBound, "\(other) \(bucket)")
                    XCTAssertGreaterThanOrEqual(size.upperBound, band.upperBound, "\(other) \(bucket)")
                }
            }
        }
    }

    /// Owner, 2026-12-22: ceilings grow with lift days past three, floors stay.
    func test_ceilingsScaleWithLiftDaysPastThree() {
        let scale: [Int: Double] = [1: 1, 2: 1, 3: 1, 4: 4.0 / 3, 5: 5.0 / 3, 6: 2]
        for (days, factor) in scale {
            for emphasis in Bands.Emphasis.allCases {
                for experience in ExperienceLevel.allCases {
                    for bucket in MuscleBucket.allCases {
                        let base = Bands.band(bucket, emphasis, experience: experience)
                        let band = Bands.band(bucket, emphasis, experience: experience, liftDays: days)
                        let label = "\(days) days \(emphasis) \(experience) \(bucket)"
                        XCTAssertEqual(band.lowerBound, base.lowerBound, label)
                        XCTAssertEqual(band.upperBound, base.upperBound * factor, accuracy: 0.001, label)
                    }
                }
            }
        }
        XCTAssertEqual(Bands.band(.shoulders, .size, experience: .intermediate, liftDays: 4), 6...16)
        XCTAssertEqual(Bands.band(.chest, .size, experience: .beginner, liftDays: 6), 6...22)  // 10.5 rounds to 11
    }

    // MARK: - A plain week of vetted lifts fits every band

    func test_upperLowerSizeWeek_fits() throws {
        try assertFits(.size, [
            ("barbell-bench-press", 4), ("barbell-bent-over-row", 4), ("barbell-overhead-press", 3),
            ("weighted-pull-up", 3), ("barbell-curl", 3),
            ("barbell-back-squat", 4), ("romanian-deadlift", 3), ("lying-leg-curl", 2),
            ("standing-calf-raise", 3), ("pallof-press", 3),
            ("incline-barbell-bench-press", 4), ("weighted-pull-up", 3), ("dumbbell-lateral-raise", 3),
            ("tricep-pushdown", 3),
            ("conventional-deadlift", 3), ("bulgarian-split-squat", 4), ("leg-extension", 2),
            ("standing-calf-raise", 3), ("front-plank", 3),
        ])
    }

    func test_upperLowerStrengthWeek_fits() throws {
        try assertFits(.strength, [
            ("barbell-bench-press", 5), ("barbell-bent-over-row", 4), ("barbell-overhead-press", 3),
            ("barbell-back-squat", 5), ("romanian-deadlift", 3), ("standing-calf-raise", 2), ("pallof-press", 3),
            ("incline-barbell-bench-press", 3), ("weighted-pull-up", 5), ("barbell-overhead-press", 3),
            ("barbell-curl", 2),
            ("conventional-deadlift", 3), ("bulgarian-split-squat", 3), ("standing-calf-raise", 2),
            ("front-plank", 3),
        ])
    }

    func test_fullBodyGeneralWeek_fits() throws {
        try assertFits(.general, [
            ("barbell-back-squat", 3), ("barbell-bench-press", 3), ("barbell-bent-over-row", 3),
            ("pallof-press", 2), ("standing-calf-raise", 2),
            ("romanian-deadlift", 3), ("barbell-overhead-press", 3), ("weighted-pull-up", 3),
            ("bulgarian-split-squat", 3), ("front-plank", 2), ("standing-calf-raise", 2),
            ("barbell-bench-press", 3), ("barbell-bent-over-row", 3), ("front-squat-barbell", 3),
            ("lying-leg-curl", 3), ("barbell-curl", 2), ("dumbbell-lateral-raise", 2),
        ])
    }

    private func assertFits(_ emphasis: Bands.Emphasis, _ week: [(slug: String, sets: Int)],
                            file: StaticString = #filePath, line: UInt = #line) throws {
        let vetted = Dictionary(CoachDatabase.shared.slotMovements().map { ($0.slug, $0.exerciseId) },
                                uniquingKeysWith: { first, _ in first })
        let rows = try week.enumerated().map { index, item in
            let id = try XCTUnwrap(vetted[item.slug], item.slug)
            return GeneratedExercise(id: "r\(index)", exerciseId: id, name: item.slug,
                                     isCompound: true, sets: item.sets, reps: "8", restSeconds: 90, rpe: "8")
        }
        let start = Date(timeIntervalSince1970: 0)
        let workout = GeneratedWorkout(title: "Lift", summary: "", exercises: rows,
                                       estimatedMinutes: 60, provenance: "")
        let ledger = SetLedger.planned(WeekPlan(
            days: [DayPlan(date: start, kind: .lift, title: "Lift", generatedWorkout: workout)],
            generatedAt: start, inputsHash: ""))
        for bucket in MuscleBucket.allCases {
            let band = Bands.band(bucket, emphasis, experience: .intermediate)
            XCTAssertTrue(band.contains(ledger.sets(bucket)),
                          "\(bucket.rawValue): \(ledger.sets(bucket)) sets, band \(band)", file: file, line: line)
        }
    }
}
