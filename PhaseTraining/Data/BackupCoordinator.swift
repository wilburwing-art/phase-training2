// BackupCoordinator.swift — backup / restore / erase state machine for the
// Profile screen.
//
// Extracted from ProfileScreen (architecture item 11): the coordinator owns
// the presentation state plus the full file-import → decode → confirm →
// restore → reload sequence, the export flow, and the full local wipe. The
// view keeps only the .sheet / .alert / .fileImporter modifiers bound to the
// published state below. The coordinator WRAPS BackupManager's atomic
// restore + RestorePhase error semantics — it never reimplements them.
//
// Store reloads take the stores as parameters (they're @EnvironmentObjects
// on the view, which a @StateObject-owned coordinator can't capture at init).

import SwiftUI

@MainActor
final class BackupCoordinator: ObservableObject {
    // Backup / restore UI state (the iOS-level presentation surfaces stay on
    // the Profile screen; DataEditorSheet just fires callbacks).
    @Published var exportURL: URL? = nil
    @Published var presentingImporter = false
    @Published var presentingShare = false
    @Published var backupError: String? = nil
    @Published var restoreCompleted = false
    // Decoded-but-not-yet-applied backup, held while the user confirms the
    // destructive overwrite. Restore only runs after explicit confirmation.
    @Published var pendingRestore: BackupEnvelope? = nil
    @Published var confirmingRestore = false
    /// When a full backup last left the app through the share sheet. Nil
    /// until the first one. Drives the Profile Data row.
    @Published private(set) var lastBackupExport: Date?
    /// The share sheet also carries the CSV export, which cannot restore the
    /// app and so does not count as a backup.
    private var sharingBackup = false
    /// When the weekly iCloud file was last written, and whether an iCloud
    /// account is signed in. Both feed the Profile Data row.
    @Published private(set) var lastICloudWrite: Date?
    @Published private(set) var iCloudSignedIn: Bool

    init(defaults: UserDefaults = .standard, signedIn: Bool = CloudBackup.isSignedIn()) {
        lastBackupExport = BackupStatus.lastExport(defaults: defaults)
        lastICloudWrite = CloudBackup.lastWrite(defaults: defaults)
        iCloudSignedIn = signedIn
    }

    func refreshCloudStatus(defaults: UserDefaults = .standard,
                            signedIn: Bool = CloudBackup.isSignedIn()) {
        lastICloudWrite = CloudBackup.lastWrite(defaults: defaults)
        iCloudSignedIn = signedIn
    }

    // MARK: - Backup / restore

    /// The lifter's logged workouts as a Strong-format CSV, through the same
    /// share sheet as the backup.
    func exportWorkoutsCSV(sessions: [SavedSession], usesImperial: Bool) {
        do {
            exportURL = try WorkoutCSVExporter.writeTempFile(
                WorkoutCSVExporter.csv(sessions: sessions, usesImperial: usesImperial))
            sharingBackup = false
            presentingShare = true
        } catch {
            backupError = "Couldn't write the CSV: \(error.localizedDescription)"
        }
    }

    /// The last weeks of logged sets as plain text, through the same share
    /// sheet. Like the CSV, it stamps no backup date.
    func exportWorkoutsText(sessions: [SavedSession], prs: [PersonalRecord], usesImperial: Bool) {
        do {
            exportURL = try SessionTextExporter.writeTempFile(
                SessionTextExporter.text(sessions: sessions.map(SessionTextExporter.Session.init),
                                         prs: prs, usesImperial: usesImperial))
            sharingBackup = false
            presentingShare = true
        } catch {
            backupError = "Couldn't write the text file: \(error.localizedDescription)"
        }
    }

    func exportBackup(defaults: UserDefaults = .standard, userDB: UserDatabase = .defaultStore()) {
        do {
            let envelope = BackupManager.snapshot(defaults: defaults, userDB: userDB)
            let url = try BackupManager.writeTempFile(envelope)
            exportURL = url
            sharingBackup = true
            presentingShare = true
        } catch {
            backupError = (error as? BackupError)?.errorDescription ?? error.localizedDescription
        }
    }

    /// The share sheet closed. A backup the user saved or sent somewhere
    /// stamps the export date; a cancelled share and a CSV export do not.
    func shareFinished(completed: Bool, defaults: UserDefaults = .standard, now: Date = Date()) {
        defer { sharingBackup = false }
        guard completed, sharingBackup else { return }
        BackupStatus.recordExport(at: now, defaults: defaults)
        lastBackupExport = now
    }

    func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let err):
            backupError = err.localizedDescription
        case .success(let urls):
            guard let url = urls.first else { return }
            let didStart = url.startAccessingSecurityScopedResource()
            defer { if didStart { url.stopAccessingSecurityScopedResource() } }
            do {
                // Decode + validate now, but defer the destructive write until
                // the user confirms — restore replaces ALL local data.
                let data = try Data(contentsOf: url)
                let envelope = try BackupManager.decode(data)
                pendingRestore = envelope
                confirmingRestore = true
            } catch {
                backupError = (error as? BackupError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    /// Apply a confirmed restore, then reload every in-memory store from its
    /// source so the UI reflects the imported data immediately — no relaunch.
    func performRestore(
        _ envelope: BackupEnvelope,
        store: MemoryStore,
        planStore: PlanStore,
        sessionStore: SessionStore,
        customStore: CustomRoutineStore,
        defaults: UserDefaults = .standard,
        userDB: UserDatabase = .shared
    ) {
        do {
            try BackupManager.restore(envelope, into: defaults, userDB: userDB)
            store.reload()
            planStore.reloadFromDefaults()
            sessionStore.reload()
            customStore.reload()
            pendingRestore = nil
            restoreCompleted = true
        } catch {
            backupError = (error as? BackupError)?.errorDescription ?? error.localizedDescription
        }
    }

    // MARK: - Danger zone

    /// Full local wipe. `MemoryStore.wipeAllUserData()` clears both storage
    /// layers (UserDefaults + the SQLite store) and cancels the pending
    /// reminders; the per-store resets drop the live @Published caches so the
    /// app falls back to the onboarding cover immediately (driven by
    /// `MemoryStore.isOnboarded`).
    ///
    /// EVERY app-lifetime store that persists itself must be reset here. The
    /// wipe removes the `pt_`-prefixed keys from disk, but a store whose
    /// in-memory array survives will write the whole pre-erase history back on
    /// its next mutation — erase, re-onboard, log one sport session, and the
    /// old log reappears. `sportLogStore`, `recentPicks` and `conversation`
    /// were resurrecting exactly that way.
    func eraseAllData(
        store: MemoryStore,
        planStore: PlanStore,
        sessionStore: SessionStore,
        customStore: CustomRoutineStore,
        sportLogStore: SportLogStore,
        recentPicks: RecentPicksStore,
        conversation: CoachConversationStore,
        activityDetection: ActivityDetectionStore,
        defaults: UserDefaults = .standard,
        userDB: UserDatabase? = nil
    ) {
        MemoryStore.wipeAllUserData(defaults: defaults, userDB: userDB)
        lastBackupExport = nil
        lastICloudWrite = nil
        store.reset()
        sessionStore.clearInMemoryState()
        customStore.reload()
        planStore.clear()
        sportLogStore.reset()
        recentPicks.clear()
        conversation.resetAll()
        activityDetection.reset()
    }
}

// MARK: - Backup status

/// When the last backup was exported and how much has been logged since.
/// The date lives in UserDefaults under a `pt_` key, so "Erase all data"
/// clears it. `BackupManager.snapshot` does not read the key, so a backup
/// file never carries its own export date.
enum BackupStatus {
    static let lastExportKey = "pt_last_backup_export_at"
    /// Workouts logged since the last export before the Data row asks for one.
    static let nudgeThreshold = 10

    static func lastExport(defaults: UserDefaults = .standard) -> Date? {
        guard let stamp = defaults.object(forKey: lastExportKey) as? Double else { return nil }
        return Date(timeIntervalSince1970: stamp)
    }

    static func recordExport(at date: Date = Date(), defaults: UserDefaults = .standard) {
        defaults.set(date.timeIntervalSince1970, forKey: lastExportKey)
    }

    /// Workouts finished after `lastExport`; all of them when there has been
    /// no export.
    static func sessionsSince(_ lastExport: Date?, sessions: [SavedSession]) -> Int {
        guard let lastExport else { return sessions.count }
        return sessions.filter { $0.endTime > lastExport }.count
    }

    /// The later of the manual export and the weekly iCloud file.
    private static func latestBackup(_ lastExport: Date?, _ iCloudWrite: Date?) -> Date? {
        switch (lastExport, iCloudWrite) {
        case let (e?, c?): return max(e, c)
        case let (e?, nil): return e
        case let (nil, c?): return c
        case (nil, nil): return nil
        }
    }

    static func needsNudge(lastExport: Date?, iCloudWrite: Date?, sessions: [SavedSession]) -> Bool {
        sessionsSince(latestBackup(lastExport, iCloudWrite), sessions: sessions) >= nudgeThreshold
    }

    /// Value text for the Profile Data row.
    static func rowValue(lastExport: Date?, iCloudWrite: Date?, iCloudSignedIn: Bool,
                         sessions: [SavedSession],
                         now: Date = Date(), calendar: Calendar = .current,
                         locale: Locale = .current) -> String {
        let latest = latestBackup(lastExport, iCloudWrite)
        let pending = sessionsSince(latest, sessions: sessions)
        if pending >= nudgeThreshold { return "\(pending) workouts not backed up" }

        func short(_ date: Date) -> String {
            let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
            var style = Date.FormatStyle.dateTime.month(.abbreviated).day()
            if !sameYear { style = style.year() }
            style.locale = locale
            style.calendar = calendar
            style.timeZone = calendar.timeZone
            return date.formatted(style)
        }

        if !iCloudSignedIn {
            guard let lastExport else { return "iCloud off · Never exported" }
            return "iCloud off · Exported \(short(lastExport))"
        }
        guard let latest else { return "Never exported" }
        if let iCloudWrite, iCloudWrite == latest { return "iCloud backup \(short(iCloudWrite))" }
        return "Exported \(short(latest))"
    }
}
