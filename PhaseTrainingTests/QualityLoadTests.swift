// QualityLoadTests.swift — per-quality daily load (user model 1.1).

import XCTest
@testable import PhaseTraining

final class QualityLoadTests: XCTestCase {

    private let monday = Date(timeIntervalSince1970: 1_759_104_000) // 2025-09-29, a Monday UTC
    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    private func at(_ day: Int, hour: Double = 0) -> Date {
        monday.addingTimeInterval(Double(day) * 86_400 + hour * 3600)
    }

    private func session(_ day: Int, minutes: Int) -> SavedSession {
        SavedSession(templateId: "t", name: "Lift", category: "", startTime: at(day, hour: 17), exercises: [],
                     feel: nil, note: nil, endTime: at(day, hour: 17).addingTimeInterval(Double(minutes) * 60),
                     duration: minutes * 60)
    }

    private func imported(_ day: Int, minutes: Int, kind: WorkoutKind) -> ImportedWorkout {
        ImportedWorkout(id: "hk-\(day)-\(kind)", source: .healthKit, kind: kind, startTime: at(day, hour: 17),
                        duration: Double(minutes) * 60, energyKcal: nil)
    }

    private func sport(_ day: Int, _ slug: String, minutes: Int) -> SportLogEntry {
        SportLogEntry(date: at(day), sport: Sport.resolve(slug: slug), durationMinutes: minutes,
                      intensity: .hard, note: nil, loggedAt: at(day, hour: 20))
    }

    private func build(sessions: [SavedSession] = [], imported: [ImportedWorkout] = [],
                       sports: [SportLogEntry] = []) -> [Date: [Quality: Double]] {
        let events = QualityLoad.build(sessions: sessions, importedWorkouts: imported, sportLogs: sports,
                                       now: at(0, hour: 8), calendar: utc)
        return Dictionary(uniqueKeysWithValues: events.map { ($0.date, $0.minutes) })
    }

    func test_emptyHistory_isNoEvents() {
        XCTAssertTrue(build().isEmpty)
    }

    func test_liftSplitsToStrengthAndHalfTissue() {
        let day = build(sessions: [session(-1, minutes: 60)])[at(-1)]
        XCTAssertEqual(day, [.strength: 60, .tissue: 30])
    }

    func test_inAppLiftAndItsHealthCopy_countOnce() {
        let byDay = build(sessions: [session(-1, minutes: 60), session(-1, minutes: 30)],
                          imported: [imported(-1, minutes: 70, kind: .strength)])
        XCTAssertEqual(byDay[at(-1)], [.strength: 90, .tissue: 45],
                       "two in-app sessions add; the watch copy of one does not stack")
    }

    func test_differentQualitiesFromDifferentSources_bothCount() {
        let byDay = build(sessions: [session(-1, minutes: 60)],
                          imported: [imported(-1, minutes: 40, kind: .cardio)])
        XCTAssertEqual(byDay[at(-1)], [.strength: 60, .tissue: 30, .aerobic: 40],
                       "a lift in-app and a run only Health saw are two workouts")
    }

    func test_sportLogAndItsWatchWorkout_countOnce() {
        let byDay = build(imported: [imported(-2, minutes: 50, kind: .cardio)],
                          sports: [sport(-2, "running", minutes: 45)])
        XCTAssertEqual(byDay[at(-2)], [.aerobic: 50])
    }

    func test_eachSportClass() {
        let byDay = build(sports: [
            sport(-1, "running", minutes: 60),
            sport(-2, "climbing", minutes: 60),
            sport(-3, "alpine-skiing", minutes: 60),
            sport(-4, "powerlifting", minutes: 60),
            sport(-5, "soccer", minutes: 60),
            sport(-6, "yoga", minutes: 60),
            sport(-7, "underwater-hockey", minutes: 60),
        ])
        XCTAssertEqual(byDay[at(-1)], [.aerobic: 60], "endurance")
        XCTAssertEqual(byDay[at(-2)], [.tissue: 60, .aerobic: 30], "climbing")
        XCTAssertEqual(byDay[at(-3)], [.tissue: 60, .aerobic: 30], "skiing")
        XCTAssertEqual(byDay[at(-4)], [.strength: 60, .tissue: 30], "strength sport")
        XCTAssertEqual(byDay[at(-5)], [.aerobic: 42, .tissue: 30], "mixed")
        XCTAssertEqual(byDay[at(-6)], [.aerobic: 18, .tissue: 18], "light")
        XCTAssertEqual(byDay[at(-7)], [.aerobic: 42, .tissue: 30], "off-catalog slug falls to mixed")
    }

    func test_healthKinds() {
        XCTAssertEqual(QualityLoad.weights(for: WorkoutKind.strength), QualityLoad.liftWeights)
        XCTAssertEqual(QualityLoad.weights(for: WorkoutKind.cardio), [.aerobic: 1.0])
        XCTAssertEqual(QualityLoad.weights(for: WorkoutKind.sport), QualityLoad.SportClass.mixed.weights)
    }

    func test_everyCatalogSportHasAClass() {
        let missing = Sport.catalog.map(\.slug).filter { QualityLoad.sportClasses[$0] == nil }
        XCTAssertEqual(missing, [])
    }

    func test_skipsAfterNowAndOutsideTheWindow() {
        let byDay = build(sessions: [session(0, minutes: 60),
                                     session(-(FormModel.windowDays + 1), minutes: 60)])
        XCTAssertTrue(byDay.isEmpty)
    }

    func test_eventsAreOldestFirst() {
        let events = QualityLoad.build(sessions: [session(-1, minutes: 30), session(-5, minutes: 30),
                                                  session(-3, minutes: 30)],
                                       importedWorkouts: [], sportLogs: [], now: at(0, hour: 8), calendar: utc)
        XCTAssertEqual(events.map(\.date), [at(-5), at(-3), at(-1)])
    }
}
