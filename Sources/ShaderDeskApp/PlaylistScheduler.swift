import AppKit
import SDCore

/// Advances assigned playlists on their intervals and on wake-from-sleep.
/// A coarse 30-second tick checks due playlists — cheap, survives clock
/// drift, and picks up interval edits without timer juggling.
@MainActor
final class PlaylistScheduler {
    private let store: LibraryStore
    // Invalidated in nonisolated deinit; Timer invalidation is thread-safe.
    private nonisolated(unsafe) var timer: Timer?
    private var wakeObserver: (any NSObjectProtocol)?

    init(store: LibraryStore) {
        self.store = store

        let timer = Timer(timeInterval: 30, repeats: true) { _ in
            Task { @MainActor [weak self] in self?.tick() }
        }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.didWake() }
        }
    }

    deinit {
        timer?.invalidate()
    }

    /// Playlists referenced by any current assignment.
    private var assignedPlaylistIDs: Set<UUID> {
        var refs = Set(store.assignments.perDisplay.values)
        if let global = store.assignments.globalItem { refs.insert(global) }
        return Set(store.playlists.map(\.id)).intersection(refs)
    }

    private func tick(now: Date = .now) {
        for id in assignedPlaylistIDs {
            guard let playlist = store.playlist(withID: id),
                  let minutes = playlist.intervalMinutes, minutes > 0 else { continue }
            let last = store.playlistStates[id]?.lastAdvance ?? .distantPast
            if now.timeIntervalSince(last) >= Double(minutes) * 60 {
                store.advancePlaylist(id, at: now)
            }
        }
    }

    private func didWake() {
        for id in assignedPlaylistIDs {
            guard let playlist = store.playlist(withID: id), playlist.changeOnWake else { continue }
            store.advancePlaylist(id)
        }
    }

    /// Manual "Next Wallpaper": advance everything currently assigned.
    func advanceAssigned() {
        for id in assignedPlaylistIDs {
            store.advancePlaylist(id)
        }
    }
}
