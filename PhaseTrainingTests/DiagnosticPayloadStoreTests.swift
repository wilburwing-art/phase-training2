import XCTest
@testable import PhaseTraining

final class DiagnosticPayloadStoreTests: XCTestCase {
    private var dir: URL!
    private var store: DiagnosticPayloadStore!
    private let sample = Data(#"{"crashDiagnostics":[{"callStackTree":{}}]}"#.utf8)

    override func setUp() {
        super.setUp()
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("DiagnosticPayloadStoreTests-\(UUID().uuidString)", isDirectory: true)
        store = DiagnosticPayloadStore(directory: dir)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: dir)
        super.tearDown()
    }

    func testSavedPayloadListsWithKinds() throws {
        let now = Date()
        store.save(sample, receivedAt: now, now: now)
        let reports = store.list(now: now)
        XCTAssertEqual(reports.count, 1)
        XCTAssertEqual(reports[0].kinds, ["crash"])
        XCTAssertEqual(try Data(contentsOf: reports[0].url), sample)
    }

    func testThirtyDayCapDropsOldFiles() throws {
        let now = Date()
        store.save(sample, receivedAt: now.addingTimeInterval(-31 * 86_400), now: now.addingTimeInterval(-31 * 86_400))
        store.save(sample, receivedAt: now.addingTimeInterval(-86_400), now: now)
        let reports = store.list(now: now)
        XCTAssertEqual(reports.count, 1)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path).count, 1)
    }

    func testRemoveAllEmptiesList() {
        let now = Date()
        store.save(sample, receivedAt: now, now: now)
        store.removeAll()
        XCTAssertTrue(store.list(now: now).isEmpty)
    }
}
