// QualityFormTests.swift — per-quality form (user model 1.2).

import XCTest
@testable import PhaseTraining

final class QualityFormTests: XCTestCase {

    private let monday = Date(timeIntervalSince1970: 1_759_104_000) // 2025-09-29, a Monday UTC
    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    private func at(_ day: Int) -> Date {
        monday.addingTimeInterval(Double(day) * 86_400)
    }

    private func load(_ minutes: [Quality: Double], on days: [Int]) -> [QualityLoadEvent] {
        days.map { QualityLoadEvent(date: at($0), minutes: minutes) }
    }

    private func form(_ events: [QualityLoadEvent], day: Int = 0,
                      params: [Quality: FormParams] = [:]) -> [Quality: QualityFormReading] {
        QualityForm.form(events: events, at: at(day), params: params, calendar: utc)
    }

    func test_prior_isTheTextbookConstants() {
        XCTAssertEqual(FormParams.prior, FormParams(fitnessDays: 42, fatigueDays: 7, gain: 3))
    }

    func test_noLoad_isEmpty() {
        XCTAssertTrue(form([]).isEmpty)
        XCTAssertTrue(form(load([.strength: 60], on: [-(FormModel.windowDays + 1)])).isEmpty,
                      "older than the window")
        XCTAssertTrue(form(load([.strength: 60], on: [0])).isEmpty, "on the target day")
    }

    func test_eachQualityRunsOnItsOwnMinutes_andMatchesFormModelOnThePrior() throws {
        let lifts = load([.strength: 60, .tissue: 30], on: stride(from: -40, to: 0, by: 2).map { $0 })
        let runs = load([.aerobic: 45], on: [-10, -3])
        let result = form(lifts + runs)

        XCTAssertEqual(Set(result.keys), [.strength, .aerobic, .tissue])
        for (quality, reading) in result {
            XCTAssertTrue(reading.isDefault, "\(quality) runs on the prior")
            let events = (lifts + runs).compactMap { e -> ReadinessEvent? in
                guard let m = e.minutes[quality] else { return nil }
                return ReadinessEvent(startTime: e.date, duration: m * 60)
            }
            let expected = try XCTUnwrap(FormModel.form(events: events, at: at(0), calendar: utc))
            XCTAssertEqual(reading.value, expected, accuracy: 1e-12, "\(quality)")
        }
        let strength = try XCTUnwrap(result[.strength]).value
        let aerobic = try XCTUnwrap(result[.aerobic]).value
        XCTAssertNotEqual(strength, aerobic, accuracy: 1e-6)
    }

    func test_aQualityWithNoMinutes_isAbsent() {
        let result = form(load([.aerobic: 60], on: [-5, -3, -1]))
        XCTAssertEqual(Set(result.keys), [.aerobic])
        XCTAssertTrue(form(load([.aerobic: 0], on: [-1])).isEmpty, "zero minutes is no load")
    }

    func test_fittedParams_clearIsDefault_andChangeOnlyThatQuality() throws {
        // Two hard weeks, then a week off before the target day.
        let events = load([.strength: 90, .tissue: 45], on: Array(-21 ..< -7))
        let slowRecovery = FormParams(fitnessDays: 42, fatigueDays: 14, gain: 3)
        let prior = form(events)
        let fitted = form(events, params: [.strength: slowRecovery])

        let s = try XCTUnwrap(fitted[.strength])
        XCTAssertFalse(s.isDefault)
        XCTAssertLessThan(s.value, try XCTUnwrap(prior[.strength]).value,
                          "slower fatigue decay leaves more fatigue a week after a hard block")
        XCTAssertEqual(fitted[.tissue], prior[.tissue], "tissue stays on the prior")
        XCTAssertEqual(fitted[.tissue]?.isDefault, true)
    }

    func test_formModel_priorParamsMatchTheDefaultCall() throws {
        let events = (-30 ..< 0).map { ReadinessEvent(startTime: at($0), duration: Double(($0 & 3) * 1800)) }
        let implicit = try XCTUnwrap(FormModel.form(events: events, at: at(0), calendar: utc))
        let explicit = try XCTUnwrap(FormModel.form(events: events, at: at(0), params: .prior, calendar: utc))
        XCTAssertEqual(implicit, explicit)
        let other = try XCTUnwrap(FormModel.form(events: events, at: at(0),
                                                 params: FormParams(fitnessDays: 28, fatigueDays: 5, gain: 2),
                                                 calendar: utc))
        XCTAssertNotEqual(implicit, other, accuracy: 1e-6)
    }
}
