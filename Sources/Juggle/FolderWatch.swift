import CoreServices
import Foundation

/// Tells the moment something changes in a set of folders (and the folders inside them), through the
/// system's file events. Used on the folders where Claude keeps a file per running session and its record
/// of each session, so a session that starts, ends or is renamed shows in Juggle within a moment, without
/// waiting for the next look.
final class FolderWatch {
    /// Called on the main thread with the paths that changed (a burst of changes comes as one call).
    var onChange: (([String]) -> Void)?

    private var stream: FSEventStreamRef?
    private(set) var paths: [String] = []

    /// Watches these folders (only those that exist), replacing what was watched before. Returns whether
    /// that changed what is watched (a change made before the watch began is then not seen by it).
    @discardableResult
    func watch(_ folders: [String]) -> Bool {
        let existing = Set(folders).filter { FileManager.default.fileExists(atPath: $0) }.sorted()
        guard existing != paths else { return false }
        stop()
        paths = existing
        guard !existing.isEmpty else { return true }

        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, eventPaths, _, _ in
            guard let info else { return }
            let watch = Unmanaged<FolderWatch>.fromOpaque(info).takeUnretainedValue()
            let list = Unmanaged<CFArray>.fromOpaque(eventPaths).takeUnretainedValue() as? [String] ?? []
            watch.onChange?(Array(list.prefix(count)))
        }
        let flags = UInt32(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer)
        guard let stream = FSEventStreamCreate(nil, callback, &context, existing as CFArray,
                                               FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.2, flags) else { return true }
        FSEventStreamSetDispatchQueue(stream, .main)
        FSEventStreamStart(stream)
        self.stream = stream
        return true
    }

    func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
        paths = []
    }

    deinit { stop() }
}
