// LegacyMotionStore.swift — removes motion files left by builds before the
// watch stopped recording (11d 4.5, 4.6).
//
// Those builds kept labeled motion from the watch in
// `Application Support/Motion/<sessionId>/<exercise>-setN.ptmotion`. Nothing
// writes there now; this deletes the directory once at launch and on
// "Erase all my data".

import Foundation

enum LegacyMotionStore {

    static func defaultRoot() -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("Motion", isDirectory: true)
    }

    static func removeAll(root: URL = defaultRoot()) {
        PersistenceLog.removeItem(at: root, "LegacyMotionStore removeItem", .data)
    }
}
