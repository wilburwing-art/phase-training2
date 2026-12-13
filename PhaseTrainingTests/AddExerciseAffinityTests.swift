// AddExerciseAffinityTests.swift — adding an exercise to a planned workout
// (Today editor, day preview sheet) records intent: every third add of the
// same name gives +1 affinity, which the swap picker order then reads.
// See MemoryStore.recordAdd and TrainingMemory.addCounts.

import XCTest
@testable import PhaseTraining

final class AddExerciseAffinityTests: XCTestCase {

    private func freshStore(_ suite: String) -> MemoryStore {
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return MemoryStore(defaults: defaults)
    }

    func test_recordAdd_promotesOnlyAtThreshold() {
        let store = freshStore("test.add.threshold")
        let threshold = MemoryStore.addPromoteThreshold
        XCTAssertEqual(threshold, 3)

        for _ in 0..<(threshold - 1) { store.recordAdd(name: "Copenhagen Plank") }
        XCTAssertNil(store.memory.exerciseAffinities["Copenhagen Plank"],
                     "No affinity before the third add")
        XCTAssertEqual(store.memory.addCounts["Copenhagen Plank"], threshold - 1)

        store.recordAdd(name: "Copenhagen Plank")
        XCTAssertEqual(store.memory.exerciseAffinities["Copenhagen Plank"], 1)

        for _ in 0..<threshold { store.recordAdd(name: "Copenhagen Plank") }
        XCTAssertEqual(store.memory.exerciseAffinities["Copenhagen Plank"], 2,
                       "Each further run of three adds gives another +1")
        XCTAssertEqual(store.memory.addCounts["Copenhagen Plank"], threshold * 2)
    }

    func test_recordAdd_countsPerExerciseAndIgnoresBlankNames() {
        let store = freshStore("test.add.perExercise")
        store.recordAdd(name: "Nordic Curl")
        store.recordAdd(name: "Nordic Curl")
        store.recordAdd(name: "Face Pull")
        store.recordAdd(name: "   ")
        XCTAssertEqual(store.memory.addCounts["Nordic Curl"], 2)
        XCTAssertEqual(store.memory.addCounts["Face Pull"], 1)
        XCTAssertNil(store.memory.addCounts[""])
        XCTAssertTrue(store.memory.exerciseAffinities.isEmpty)
    }

    func test_recordAdd_stacksOnExistingAffinity() {
        let store = freshStore("test.add.stack")
        store.recordSwap(out: "Leg Press", in: "Goblet Squat")
        for _ in 0..<MemoryStore.addPromoteThreshold { store.recordAdd(name: "Goblet Squat") }
        XCTAssertEqual(store.memory.exerciseAffinities["Goblet Squat"], 2)
    }

    func test_recordAdd_persistsAcrossStoreReload() {
        let suite = "test.add.persist"
        let store = freshStore(suite)
        store.recordAdd(name: "Nordic Curl")
        let reopened = MemoryStore(defaults: UserDefaults(suiteName: suite)!)
        XCTAssertEqual(reopened.memory.addCounts["Nordic Curl"], 1)
    }

    func test_payloadWithoutAddCounts_decodesToEmpty() throws {
        var m = TrainingMemory()
        m.exerciseAffinities = ["Front Squat": 3]
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(m)) as! [String: Any]
        XCTAssertNotNil(json["addCounts"], "encoder writes the new key")
        json.removeValue(forKey: "addCounts")
        let old = try JSONSerialization.data(withJSONObject: json)
        let decoded = try JSONDecoder().decode(TrainingMemory.self, from: old)
        XCTAssertTrue(decoded.addCounts.isEmpty)
        XCTAssertEqual(decoded.exerciseAffinities["Front Squat"], 3)
    }

    func test_threeAdds_floatExerciseInSwapPickerOrder() {
        let all = CoachDatabase.shared.searchExercises(
            search: nil, muscleSlugs: [], patternSlugs: [], modality: nil, difficulty: nil,
            environment: nil, compoundOnly: nil, userSportSlugs: []).exercises
        guard all.count > 10 else {
            return XCTFail("catalog returned \(all.count) exercises; see CatalogAvailabilityTests")
        }
        let added = all[9]
        let store = freshStore("test.add.order")
        for _ in 0..<MemoryStore.addPromoteThreshold { store.recordAdd(name: added.name) }
        let out = ExerciseSearch.preferenceOrdered(all, affinities: store.memory.exerciseAffinities)
        XCTAssertEqual(out.first?.id, added.id)
    }
}
