import XCTest
@testable import PhaseTraining

final class PersistenceLogTests: XCTestCase {
    private struct Boom: Error {}

    func testAttemptReturnsValueOnSuccess() {
        XCTAssertEqual(PersistenceLog.attempt("test", .app, { 42 }), 42)
    }

    func testAttemptReturnsNilOnThrow() {
        let result: Int? = PersistenceLog.attempt("test", .app, { throw Boom() })
        XCTAssertNil(result)
    }

    func testRemoveItemMissingFileIsHarmless() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        PersistenceLog.removeItem(at: url, "test", .app)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testRemoveItemDeletesExistingFile() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("x".utf8).write(to: url)
        PersistenceLog.removeItem(at: url, "test", .app)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }
}
