import AppKit
import Combine
import SDCore
import SDEngine

/// The conductor: owns the desktop windows and their renderers.
/// Phase 1 scope: one shader wallpaper on the main display.
@MainActor
final class EngineController: ObservableObject {
    @Published private(set) var isRunning = false
    @Published private(set) var lastError: String?

    private let clock = RenderClock()
    private var windows: [DesktopWindow] = []
    private var renderers: [any WallpaperRenderer] = []
    private var spaceObserver: (any NSObjectProtocol)?

    init() {
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.assertPlacement()
            }
        }
    }

    func start() {
        guard !isRunning else { return }
        guard let screen = NSScreen.main else {
            lastError = "No display found"
            return
        }
        lastError = nil

        do {
            let window = DesktopWindow(screenFrame: screen.frame)
            let renderer = try ShaderRenderer(clock: clock)
            try renderer.compile(fragmentSource: BuiltinShaders.defaultFragment)
            renderer.attach(to: window.contentView!)

            let scale = Float(screen.backingScaleFactor)
            let size = SIMD2(Float(screen.frame.width) * scale, Float(screen.frame.height) * scale)
            renderer.update(viewport: ViewportInfo(drawableSize: size, scale: scale))

            window.assertDesktopPlacement()
            windows = [window]
            renderers = [renderer]
            isRunning = true
        } catch {
            lastError = error.localizedDescription
            stop()
        }
    }

    func stop() {
        for renderer in renderers { renderer.detach() }
        for window in windows { window.orderOut(nil) }
        renderers = []
        windows = []
        isRunning = false
    }

    private func assertPlacement() {
        for window in windows { window.assertDesktopPlacement() }
    }
}
