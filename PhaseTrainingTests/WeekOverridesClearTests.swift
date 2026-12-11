// WeekOverridesClearTests.swift — characterization tests for the
// WeekOverrides convenience surface: clearDate(_:), hasAnythingFor(date:),
// and customRoutineId(for:).
//
// All dates are anchored to a fixed Monday (May 11, 2026) so the tests are
// deterministic across CI clocks. Matching is same-day (Calendar
// isDate(_:inSameDayAs:)), so keys stored at any time of day must behave
// like their startOfDay equivalents.

import XCTest
@testable import PhaseTraining

final class WeekOverridesClearTests: XCTestCase {

    private let cal = Calendar.current

    // MARK: - Fixtures

    /// Fixed-Monday anchor so dates are deterministic across CI clocks.
    private func mondayAnchor() -> Date {
        var c = DateComponents()
        c.year = 2026; c.month = 5; c.day = 11   // Monday, May 11, 2026
        return cal.date(from: c)!
    }

    /// Day `offset` from the Monday anchor, optionally at a specific time.
    private func day(_ offset: Int, hour: Int = 0, minute: Int = 0) -> Date {
        let base = cal.date(byAdding: .day, value: offset, to: mondayAnchor())!
        return cal.date(bySettingHour: hour, minute: minute, second: 0, of: base)!
    }

    private func event(on date: Date, title: String = "Climb gym") -> WeekEvent {
        WeekEvent(date: date, title: title, kind: .sportSession, sport: nil)
    }

    private func freshOverrides() -> WeekOverrides {
        WeekOverrides(weekStart: mondayAnchor())
    }

    // MARK: - clearDate

    func test_clearDate_removesEventsForDate() {
        let tuesday = day(1)
        var o = freshOverrides()
        o.events = [event(on: tuesday)]

        o.clearDate(tuesday)

        XCTAssertTrue(o.events.isEmpty)
    }

    func test_clearDate_removesAllEventsOnSameDate() {
        let tuesday = day(1)
        var o = freshOverrides()
        o.events = [event(on: tuesday, title: "Morning climb"),
                    event(on: day(1, hour: 18), title: "Evening climb")]

        o.clearDate(tuesday)

        XCTAssertTrue(o.events.isEmpty, "both same-day events should be cleared")
    }

    func test_clearDate_removesDayOverrideForDate() {
        let wednesday = day(2)
        var o = freshOverrides()
        o.dayOverrides = [wednesday: .rest]

        o.clearDate(wednesday)

        XCTAssertTrue(o.dayOverrides.isEmpty)
    }

    func test_clearDate_removesCustomRoutineForDate() {
        let thursday = day(3)
        var o = freshOverrides()
        o.customRoutineByDate = [thursday: "leg-day-uuid"]

        o.clearDate(thursday)

        XCTAssertTrue(o.customRoutineByDate.isEmpty)
    }

    func test_clearDate_leavesOtherDatesUntouched() {
        let tuesday = day(1)
        let friday = day(4)
        var o = freshOverrides()
        o.events = [event(on: tuesday), event(on: friday, title: "Race")]
        o.dayOverrides = [tuesday: .rest, friday: .lift(routineId: 7, focus: .legs)]
        o.customRoutineByDate = [tuesday: "tue-routine", friday: "fri-routine"]
        o.weekTone = .recovery

        o.clearDate(tuesday)

        XCTAssertEqual(o.events.map(\.title), ["Race"])
        XCTAssertEqual(o.dayOverrides, [friday: .lift(routineId: 7, focus: .legs)])
        XCTAssertEqual(o.customRoutineByDate, [friday: "fri-routine"])
        XCTAssertEqual(o.weekTone, .recovery, "clearDate is per-date; week-level tone survives")
    }

    func test_clearDate_doesNotTouchUnavailableDays() {
        // Per the doc comment: unavailableDays is keyed by weekday, so
        // clearDate leaves it alone — the caller decides whether to clear it.
        let tuesday = day(1)
        var o = freshOverrides()
        o.unavailableDays = [.tuesday]
        o.dayOverrides = [tuesday: .rest]

        o.clearDate(tuesday)

        XCTAssertEqual(o.unavailableDays, [.tuesday])
        XCTAssertTrue(o.dayOverrides.isEmpty)
    }

    func test_clearDate_matchesKeysStoredAtAnyTimeOfDay() {
        // Keys stored mid-afternoon must be cleared by a startOfDay query
        // (and vice versa) because matching is same-day, not exact-instant.
        let wednesdayAfternoon = day(2, hour: 15, minute: 30)
        let wednesdayMidnight = day(2)
        var o = freshOverrides()
        o.dayOverrides = [wednesdayAfternoon: .sport(sportSlug: "climbing")]
        o.customRoutineByDate = [wednesdayMidnight: "wed-routine"]
        o.events = [event(on: wednesdayAfternoon)]

        o.clearDate(day(2, hour: 9, minute: 5))

        XCTAssertTrue(o.dayOverrides.isEmpty)
        XCTAssertTrue(o.customRoutineByDate.isEmpty)
        XCTAssertTrue(o.events.isEmpty)
    }

    func test_clearDate_noopWhenNothingStored() {
        var o = freshOverrides()
        o.clearDate(day(0))

        XCTAssertTrue(o.events.isEmpty)
        XCTAssertTrue(o.dayOverrides.isEmpty)
        XCTAssertTrue(o.customRoutineByDate.isEmpty)
        XCTAssertEqual(o.weekStart, mondayAnchor())
    }

    func test_clearDate_doesNotAffectAdjacentDays() {
        let tuesday = day(1)
        let monday = day(0)
        let wednesday = day(2)
        var o = freshOverrides()
        o.dayOverrides = [monday: .rest, tuesday: .rest, wednesday: .rest]

        o.clearDate(tuesday)

        XCTAssertEqual(Set(o.dayOverrides.keys), [monday, wednesday])
    }

    // MARK: - hasAnythingFor

    func test_hasAnythingFor_falseWhenClean() {
        let o = freshOverrides()
        for offset in 0..<7 {
            XCTAssertFalse(o.hasAnythingFor(date: day(offset)))
        }
    }

    func test_hasAnythingFor_trueForUnavailableWeekday() {
        var o = freshOverrides()
        o.unavailableDays = [.tuesday]

        XCTAssertTrue(o.hasAnythingFor(date: day(1)), "Tue is marked unavailable")
        XCTAssertFalse(o.hasAnythingFor(date: day(0)), "Mon is untouched")
    }

    func test_hasAnythingFor_trueForEvent() {
        var o = freshOverrides()
        o.events = [event(on: day(4))]

        XCTAssertTrue(o.hasAnythingFor(date: day(4)))
        XCTAssertFalse(o.hasAnythingFor(date: day(3)))
    }

    func test_hasAnythingFor_trueForDayOverride() {
        var o = freshOverrides()
        o.dayOverrides = [day(5): .lift(routineId: nil, focus: .push)]

        XCTAssertTrue(o.hasAnythingFor(date: day(5)))
        XCTAssertFalse(o.hasAnythingFor(date: day(6)))
    }

    func test_hasAnythingFor_trueForCustomRoutine() {
        var o = freshOverrides()
        o.customRoutineByDate = [day(3): "custom-id"]

        XCTAssertTrue(o.hasAnythingFor(date: day(3)))
        XCTAssertFalse(o.hasAnythingFor(date: day(2)))
    }

    func test_hasAnythingFor_normalizesTimeOfDay() {
        // Entry stored at 15:30; queries at startOfDay and 23:59 of the same
        // calendar day must both match.
        var o = freshOverrides()
        o.dayOverrides = [day(2, hour: 15, minute: 30): .rest]

        XCTAssertTrue(o.hasAnythingFor(date: day(2)))
        XCTAssertTrue(o.hasAnythingFor(date: day(2, hour: 23, minute: 59)))
        XCTAssertFalse(o.hasAnythingFor(date: day(1, hour: 23, minute: 59)),
                       "late Tuesday is still a different day than Wednesday")
    }

    func test_hasAnythingFor_falseAfterClearDate_whenNoWeekdayBlock() {
        let saturday = day(5)
        var o = freshOverrides()
        o.events = [event(on: saturday)]
        o.dayOverrides = [saturday: .rest]
        o.customRoutineByDate = [saturday: "sat-routine"]

        o.clearDate(saturday)

        XCTAssertFalse(o.hasAnythingFor(date: saturday))
    }

    // MARK: - customRoutineId(for:)

    func test_customRoutineId_returnsIdForMatchingDate() {
        var o = freshOverrides()
        o.customRoutineByDate = [day(3): "thu-legs"]

        XCTAssertEqual(o.customRoutineId(for: day(3)), "thu-legs")
    }

    func test_customRoutineId_nilWhenUnset() {
        let o = freshOverrides()
        XCTAssertNil(o.customRoutineId(for: day(0)))
    }

    func test_customRoutineId_nilForDifferentDay() {
        var o = freshOverrides()
        o.customRoutineByDate = [day(3): "thu-legs"]

        XCTAssertNil(o.customRoutineId(for: day(4)))
    }

    func test_customRoutineId_matchesAcrossTimeOfDay() {
        var o = freshOverrides()
        o.customRoutineByDate = [day(1, hour: 6): "tue-routine"]

        XCTAssertEqual(o.customRoutineId(for: day(1, hour: 21, minute: 45)), "tue-routine")
    }

    // MARK: - Prescription refresh

    func test_prescriptionRefreshMode_matchesAcrossTimeOfDay() {
        var o = freshOverrides()
        o.setPrescriptionRefresh(.fullRefresh, for: day(2, hour: 8, minute: 30))

        XCTAssertEqual(o.prescriptionRefreshMode(for: day(2, hour: 22)), .fullRefresh)
        XCTAssertNil(o.prescriptionRefreshMode(for: day(3)))
    }

    func test_setPrescriptionRefresh_replacesSameDayKey_andNilClears() {
        var o = freshOverrides()
        o.setPrescriptionRefresh(.fullRefresh, for: day(2, hour: 8))
        o.setPrescriptionRefresh(.weightsOnly, for: day(2, hour: 19))

        XCTAssertEqual(o.prescriptionRefreshByDate?.count, 1,
                       "same-day set must replace, not duplicate")
        XCTAssertEqual(o.prescriptionRefreshMode(for: day(2)), .weightsOnly)

        o.setPrescriptionRefresh(nil, for: day(2))
        XCTAssertNil(o.prescriptionRefreshMode(for: day(2)))
        XCTAssertNil(o.prescriptionRefreshByDate, "empty map collapses to nil")
    }

    func test_clearDate_removesPrescriptionRefreshForDate() {
        var o = freshOverrides()
        o.customRoutineByDate = [day(2): "wed-push"]
        o.setPrescriptionRefresh(.weightsOnly, for: day(2))
        o.setPrescriptionRefresh(.fullRefresh, for: day(4))

        o.clearDate(day(2))

        XCTAssertNil(o.prescriptionRefreshMode(for: day(2)),
                     "refresh clears with the day's custom override")
        XCTAssertEqual(o.prescriptionRefreshMode(for: day(4)), .fullRefresh,
                       "other days' refresh picks survive")
    }

    /// Legacy persisted payloads predate prescriptionRefreshByDate. The field
    /// is Optional (weekTone pattern) precisely so the synthesized decoder
    /// treats a missing key as nil instead of throwing keyNotFound — which
    /// would nuke the whole week's overrides via PlanStore's try? decode.
    func test_decodesLegacyPayloadWithoutRefreshKey() throws {
        var o = freshOverrides()
        o.customRoutineByDate = [day(1): "tue-routine"]
        o.setPrescriptionRefresh(.fullRefresh, for: day(1))

        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .secondsSince1970
        let data = try enc.encode(o)
        // Simulate a legacy payload: strip the new key entirely.
        var json = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any])
        json.removeValue(forKey: "prescriptionRefreshByDate")
        let legacy = try JSONSerialization.data(withJSONObject: json)

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .secondsSince1970
        let decoded = try dec.decode(WeekOverrides.self, from: legacy)

        XCTAssertNil(decoded.prescriptionRefreshByDate)
        XCTAssertEqual(decoded.customRoutineId(for: day(1)), "tue-routine",
                       "the rest of the payload decodes unchanged")
    }

    /// keptLiftIndexByDate follows the same Optional rule: an old payload
    /// without the key decodes, and the rest of the week survives.
    func test_decodesLegacyPayloadWithoutKeptLiftIndexKey() throws {
        var o = freshOverrides()
        o.customRoutineByDate = [day(1): "tue-routine"]
        o.setKeptLiftIndex(2, for: day(3))

        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .secondsSince1970
        var json = try XCTUnwrap(
            JSONSerialization.jsonObject(with: try enc.encode(o)) as? [String: Any])
        json.removeValue(forKey: "keptLiftIndexByDate")
        let legacy = try JSONSerialization.data(withJSONObject: json)

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .secondsSince1970
        let decoded = try dec.decode(WeekOverrides.self, from: legacy)

        XCTAssertNil(decoded.keptLiftIndexByDate)
        XCTAssertEqual(decoded.customRoutineId(for: day(1)), "tue-routine")
    }

    /// 2.28: a moved reason lives and dies with its kept index, and an old
    /// payload without `movedReasonByDate` decodes.
    func test_movedReason_followsItsKeptIndex_andDecodesLegacyPayload() throws {
        var o = freshOverrides()
        o.setKeptLiftIndex(2, for: day(3), movedReason: "Moved from Mon: missed")
        XCTAssertEqual(o.movedReason(on: day(3)), "Moved from Mon: missed")

        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .secondsSince1970
        var json = try XCTUnwrap(
            JSONSerialization.jsonObject(with: try enc.encode(o)) as? [String: Any])
        XCTAssertNotNil(json.removeValue(forKey: "movedReasonByDate"))
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .secondsSince1970
        let legacy = try dec.decode(WeekOverrides.self, from: try JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(legacy.movedReasonByDate)
        XCTAssertEqual(legacy.keptLiftIndex(on: day(3)), 2)

        o.setKeptLiftIndex(1, for: day(3))
        XCTAssertNil(o.movedReason(on: day(3)), "a later write is the user's move")
        o.setKeptLiftIndex(2, for: day(3), movedReason: "x")
        o.clearDate(day(3))
        XCTAssertNil(o.movedReasonByDate)
    }

    /// arcDeload follows the same Optional rule: an old payload without the
    /// key decodes, and the rest of the week survives.
    func test_decodesLegacyPayloadWithoutArcDeloadKey() throws {
        var o = freshOverrides()
        o.customRoutineByDate = [day(1): "tue-routine"]
        o.weekTone = .busy
        o.arcDeload = .applied

        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .secondsSince1970
        var json = try XCTUnwrap(
            JSONSerialization.jsonObject(with: try enc.encode(o)) as? [String: Any])
        XCTAssertNotNil(json["arcDeload"])
        json.removeValue(forKey: "arcDeload")
        let legacy = try JSONSerialization.data(withJSONObject: json)

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .secondsSince1970
        let decoded = try dec.decode(WeekOverrides.self, from: legacy)

        XCTAssertNil(decoded.arcDeload)
        XCTAssertEqual(decoded.weekTone, .busy)
        XCTAssertEqual(decoded.customRoutineId(for: day(1)), "tue-routine")
    }

    func test_clearDate_dropsOnlyThatDatesDetails() {
        var o = freshOverrides()
        o.setDetails(DayDetails(kind: .lift, minutes: 30), for: day(1, hour: 15))
        o.setDetails(DayDetails(kind: .sport, note: "4x8"), for: day(2))

        o.clearDate(day(1))

        XCTAssertNil(o.details(on: day(1)))
        XCTAssertEqual(o.details(on: day(2))?.note, "4x8")
        o.clearDate(day(2))
        XCTAssertNil(o.detailsByDate)
    }

    /// Overrides saved before 2.18 decode without `detailsByDate`.
    func test_detailsByDate_roundTripsAndDecodesLegacyPayload() throws {
        var o = freshOverrides()
        o.weekTone = .busy
        o.setDetails(DayDetails(kind: .sport, sportSlug: "climbing", minutes: 45, title: "Climb", note: "4x8"), for: day(2))
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .secondsSince1970
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .secondsSince1970
        let data = try enc.encode(o)
        XCTAssertEqual(try dec.decode(WeekOverrides.self, from: data).detailsByDate, o.detailsByDate)

        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNotNil(json.removeValue(forKey: "detailsByDate"))
        let old = try dec.decode(WeekOverrides.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(old.detailsByDate)
        XCTAssertEqual(old.weekTone, .busy)
    }

    func test_clearDate_dropsKeptLiftIndex() {
        var o = freshOverrides()
        o.setKeptLiftIndex(1, for: day(2))
        o.setKeptLiftIndex(0, for: day(4))
        o.clearDate(day(2))
        XCTAssertNil(o.keptLiftIndex(on: day(2)))
        XCTAssertEqual(o.keptLiftIndex(on: day(4)), 0)
    }
}
