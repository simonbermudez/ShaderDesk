import AppKit
import CoreGraphics
import SDCore
import SDEngine

/// In-app "screensaver": after a configurable idle period, ShaderDesk covers
/// every display with a fullscreen window (above normal content) running the
/// assigned wallpaper, and dismisses it on the first keyboard/mouse input.
///
/// This is the reliable path on macOS 26, where third-party `.saver` bundles
/// run in the problematic sandboxed legacyScreenSaver host. It reuses the same
/// renderers as the desktop engine.
@MainActor
final class IdleScreensaver {
    /// 0 disables the idle screensaver.
    var idleSeconds: TimeInterval = 0 {
        didSet { restartTimerIfNeeded() }
    }

    private let store: LibraryStore
    private let makeRenderer: (WallpaperItem) throws -> any WallpaperRenderer
    private let clock = RenderClock()

    private var pollTimer: Timer?
    private var windows: [DesktopWindow] = []
    private var renderers: [any WallpaperRenderer] = []
    private var monitor: Any?
    private(set) var isActive = false

    init(store: LibraryStore, makeRenderer: @escaping (WallpaperItem) throws -> any WallpaperRenderer) {
        self.store = store
        self.makeRenderer = makeRenderer
    }

    private func restartTimerIfNeeded() {
        pollTimer?.invalidate()
        pollTimer = nil
        guard idleSeconds > 0 else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { _ in
            Task { @MainActor [weak self] in self?.tick() }
        }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func tick() {
        guard idleSeconds > 0, !isActive else { return }
        // System-wide idle time since the last input event of any kind.
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .init(rawValue: ~0)!)
        if idle >= idleSeconds {
            activate()
        }
    }

    func activate() {
        guard !isActive else { return }
        isActive = true

        let itemID = store.resolveWallpaper(store.assignments.globalItem) ?? WallpaperItem.builtinAurora.id
        guard let item = store.item(withID: itemID) else { isActive = false; return }

        for screen in NSScreen.screens {
            let window = DesktopWindow(screenFrame: screen.frame)
            window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)))
            window.ignoresMouseEvents = false
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenNone]
            if let renderer = try? makeRenderer(item) {
                renderer.attach(to: window.contentView!)
                let scale = Float(screen.backingScaleFactor)
                renderer.update(viewport: ViewportInfo(
                    drawableSize: SIMD2(Float(screen.frame.width) * scale,
                                        Float(screen.frame.height) * scale),
                    scale: scale
                ))
                renderers.append(renderer)
            }
            window.orderFrontRegardless()
            windows.append(window)
        }

        // Dismiss on any local or global input.
        monitor = NSEvent.addLocalMonitorForEvents(
            matching: [.keyDown, .mouseMoved, .leftMouseDown, .rightMouseDown, .scrollWheel]
        ) { [weak self] event in
            self?.deactivate()
            return event
        }
        NSEvent.addGlobalMonitorForEvents(
            matching: [.keyDown, .mouseMoved, .leftMouseDown, .rightMouseDown, .scrollWheel]
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.deactivate() }
        }
    }

    func deactivate() {
        guard isActive else { return }
        isActive = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        for renderer in renderers { renderer.detach() }
        for window in windows { window.orderOut(nil) }
        renderers = []
        windows = []
    }
}
