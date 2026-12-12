// DiagnosticPayloadStore.swift: on-device MetricKit diagnostic payloads.
//
// One raw JSON file per payload under Application Support/Diagnostics. Nothing
// leaves the device unless the user shares a file.

import Foundation
import OSLog

struct DiagnosticReport: Equatable {
    let url: URL
    let date: Date
    let kinds: [String]
}

final class DiagnosticPayloadStore {
    static let shared = DiagnosticPayloadStore(directory: defaultDirectory())

    static let retention: TimeInterval = 30 * 24 * 60 * 60

    private static let kindKeys: [(key: String, label: String)] = [
        ("crashDiagnostics", "crash"),
        ("hangDiagnostics", "hang"),
        ("diskWriteExceptionDiagnostics", "disk write")
    ]

    private let directory: URL
    private let lock = NSLock()
    private let log = Logger(subsystem: "PhaseTraining", category: "diagnostics")

    init(directory: URL) {
        self.directory = directory
    }

    static func defaultDirectory() -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("Diagnostics", isDirectory: true)
    }

    static func removeAll() {
        shared.removeAll()
    }

    func save(_ json: Data, receivedAt: Date, now: Date = Date()) {
        lock.lock()
        defer { lock.unlock() }
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            let short = UUID().uuidString.prefix(8)
            let name = "\(Int(receivedAt.timeIntervalSince1970))-\(short).json"
            try json.write(to: directory.appendingPathComponent(name), options: .atomic)
        } catch {
            log.error("Diagnostic write failed: \(error.localizedDescription)")
        }
        prune(now: now)
    }

    func list(now: Date = Date()) -> [DiagnosticReport] {
        lock.lock()
        defer { lock.unlock() }
        prune(now: now)
        return files().compactMap { url, date in
            DiagnosticReport(url: url, date: date, kinds: Self.kinds(in: url))
        }
        .sorted { $0.date > $1.date }
    }

    func removeAll() {
        lock.lock()
        defer { lock.unlock() }
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        do {
            try FileManager.default.removeItem(at: directory)
        } catch {
            log.error("Diagnostic erase failed: \(error.localizedDescription)")
        }
    }

    // Caller holds the lock.
    private func prune(now: Date) {
        for (url, date) in files() where now.timeIntervalSince(date) > Self.retention {
            do {
                try FileManager.default.removeItem(at: url)
            } catch {
                log.error("Diagnostic prune failed: \(error.localizedDescription)")
            }
        }
    }

    private func files() -> [(URL, Date)] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return urls.compactMap { url in
            guard url.pathExtension == "json",
                  let stamp = url.deletingPathExtension().lastPathComponent
                    .split(separator: "-").first.flatMap({ TimeInterval($0) })
            else { return nil }
            return (url, Date(timeIntervalSince1970: stamp))
        }
    }

    private static func kinds(in url: URL) -> [String] {
        guard let data = try? Data(contentsOf: url),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [] }
        return kindKeys.filter { object[$0.key] != nil }.map(\.label)
    }
}
