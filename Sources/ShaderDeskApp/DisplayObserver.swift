import AppKit
import SDCore

/// Watches display arrangement changes and emits debounced `ScreenTopology`
/// snapshots. macOS fires `didChangeScreenParametersNotification` in bursts
/// during hot-plug and resolution changes, so changes settle for 500 ms before
/// the engine reconciles.
@MainActor
final class DisplayObserver {
    // Removed in nonisolated deinit; NotificationCenter token removal is thread-safe.
    private nonisolated(unsafe) var observer: (any NSObjectProtocol)?
    private var debounceTask: Task<Void, Never>?
    private let onChange: (ScreenTopology) -> Void

    init(onChange: @escaping (ScreenTopology) -> Void) {
        self.onChange = onChange
        observer = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.scheduleEmit()
            }
        }
    }

    deinit {
        debounceTask?.cancel()
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    static func currentTopology() -> ScreenTopology {
        let screens = NSScreen.screens.compactMap { screen -> ScreenInfo? in
            guard let number = screen.deviceDescription[
                NSDeviceDescriptionKey("NSScreenNumber")
            ] as? NSNumber else { return nil }
            let displayID = CGDirectDisplayID(number.uint32Value)
            return ScreenInfo(
                id: DisplayIdentity.uuidString(for: displayID),
                displayID: displayID,
                frame: screen.frame,
                scale: screen.backingScaleFactor,
                name: screen.localizedName
            )
        }
        return ScreenTopology(screens: screens)
    }

    private func scheduleEmit() {
        debounceTask?.cancel()
        debounceTask = Task { [onChange] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            onChange(Self.currentTopology())
        }
    }
}
