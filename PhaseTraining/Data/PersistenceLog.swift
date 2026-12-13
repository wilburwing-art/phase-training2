import Foundation
import OSLog

/// One place to record write, encode and file failures that the caller
/// otherwise drops. Every helper returns what `try?` returned.
enum PersistenceLog {
    enum Area: String { case data, plan, sync, health, coach, app }

    static let subsystem = "com.phasetraining.app"
    private static let loggers: [Area: Logger] = Dictionary(uniqueKeysWithValues:
        [Area.data, .plan, .sync, .health, .coach, .app].map { ($0, Logger(subsystem: subsystem, category: $0.rawValue)) })

    static func logger(_ area: Area) -> Logger { loggers[area]! }

    /// Runs `body`. On a throw, logs `op` (public) and the error (private)
    /// and returns nil, the same result `try?` gave.
    @discardableResult
    static func attempt<T>(_ op: String, _ area: Area, _ body: () throws -> T) -> T? {
        do { return try body() } catch {
            logger(area).error("\(op, privacy: .public) failed: \(String(describing: error), privacy: .private)")
            return nil
        }
    }

    /// `FileManager.removeItem` that logs any failure except "no such file",
    /// which callers use as "make sure it is gone".
    static func removeItem(at url: URL, _ op: String, _ area: Area) {
        do { try FileManager.default.removeItem(at: url) } catch {
            guard !isNoSuchFile(error) else { return }
            logger(area).error("\(op, privacy: .public) failed: \(String(describing: error), privacy: .private)")
        }
    }

    private static func isNoSuchFile(_ error: Error) -> Bool {
        if (error as? CocoaError)?.code == .fileNoSuchFile { return true }
        let ns = error as NSError
        if ns.domain == NSCocoaErrorDomain && ns.code == NSFileNoSuchFileError { return true }
        if ns.domain == NSPOSIXErrorDomain && ns.code == Int(ENOENT) { return true }
        return false
    }
}
