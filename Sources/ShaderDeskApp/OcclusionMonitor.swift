import AppKit
import SDCore

/// Detects which displays are fully covered by an opaque window (a fullscreen
/// app, a maximized window). `NSWindow.occlusionState` is unreliable for
/// desktop-level windows — the WindowServer treats them as always-visible
/// wallpaper — so this scans the on-screen window list instead.
///
/// A display counts as occluded when some normal-layer, near-opaque window
/// (not ours, not the desktop/menu-bar) covers essentially all of its frame.
/// A short hysteresis avoids flapping during Mission Control / Stage Manager.
@MainActor
final class OcclusionMonitor {
    /// Called with the set of occluded display UUIDs whenever it changes.
    var onChange: ((Set<String>) -> Void)?

    private nonisolated(unsafe) var timer: Timer?
    private var activationObserver: (any NSObjectProtocol)?
    private var occluded: Set<String> = []
    private var pendingClear: [String: Date] = [:]
    private let ownPID = ProcessInfo.processInfo.processIdentifier

    private var topology = ScreenTopology(screens: [])

    init() {
        // Re-scan when the frontmost app changes (fullscreen enter/exit) and on
        // a slow timer to catch cases without an activation event.
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.scan() }
        }
        let timer = Timer(timeInterval: 2, repeats: true) { _ in
            Task { @MainActor [weak self] in self?.scan() }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    deinit { timer?.invalidate() }

    func updateTopology(_ topology: ScreenTopology) {
        self.topology = topology
        scan()
    }

    private func scan(now: Date = Date()) {
        guard !topology.screens.isEmpty else { return }
        guard let infoList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
        ) as? [[String: Any]] else { return }

        // Opaque, normal-layer windows from other apps.
        let coveringRects: [CGRect] = infoList.compactMap { info in
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != ownPID,
                  let alpha = info[kCGWindowAlpha as String] as? Double, alpha > 0.95,
                  let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary)
            else { return nil }
            return rect
        }

        // CGDisplayBounds returns each display's rect in the SAME top-left
        // Quartz space as the window list, so no AppKit flip is needed.
        var nowOccluded: Set<String> = []
        for screen in topology.screens {
            let displayRect = CGDisplayBounds(screen.displayID)
            let area = displayRect.width * displayRect.height
            guard area > 0 else { continue }
            let covered = coveringRects.contains { rect in
                let inter = rect.intersection(displayRect)
                return !inter.isNull && (inter.width * inter.height) >= area * 0.92
            }
            if covered { nowOccluded.insert(screen.id) }
        }

        // Hysteresis: apply occlusion immediately, but delay clearing by 1s so
        // a transient uncover (Mission Control) doesn't cause a flash of motion.
        var next = occluded
        for id in nowOccluded {
            next.insert(id)
            pendingClear.removeValue(forKey: id)
        }
        for id in occluded where !nowOccluded.contains(id) {
            let since = pendingClear[id] ?? now
            pendingClear[id] = since
            if now.timeIntervalSince(since) >= 1.0 {
                next.remove(id)
                pendingClear.removeValue(forKey: id)
            }
        }

        if next != occluded {
            occluded = next
            onChange?(next)
        }
        // Keep polling while a clear is pending.
        if !pendingClear.isEmpty { scheduleFollowUp() }
    }

    private func scheduleFollowUp() {
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            self?.scan()
        }
    }
}
