import AVFoundation
import ScreenSaver
import SDCore
import SDEngine

/// Classic `.saver` bundle entry point. Runs inside the sandboxed
/// legacyScreenSaver host, so it reads the app-mirrored `saver-config.json`
/// (see SaverContentMirror) from its own container — never Application Support.
///
/// Stateless by design: it re-reads config on every start, because
/// legacyScreenSaver leaks and reuses instances unpredictably.
///
/// `@objc` keeps the class name un-mangled so Info.plist's NSPrincipalClass
/// (`ShaderDeskSaverView`) resolves at load time.
@objc(ShaderDeskSaverView)
final class ShaderDeskSaverView: ScreenSaverView {
    private let clock = RenderClock()
    private var renderer: (any WallpaperRenderer)?

    override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        animationTimeInterval = 1.0 / 30
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func startAnimation() {
        super.startAnimation()
        loadRenderer()
    }

    override func stopAnimation() {
        super.stopAnimation()
        teardown()
    }

    // legacyScreenSaver sometimes drops the view without stopAnimation; also
    // tear down when detached from a window.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { teardown() }
    }

    private func configURL() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/ShaderDesk")
            .appendingPathComponent(SaverConfig.fileName)
    }

    private func loadRenderer() {
        teardown()
        wantsLayer = true
        guard let data = try? Data(contentsOf: configURL()),
              let config = try? JSONDecoder().decode(SaverConfig.self, from: data) else {
            return
        }

        let mediaDir = configURL().deletingLastPathComponent().appendingPathComponent("Media")
        let built: (any WallpaperRenderer)?
        switch config.content {
        case .shader(let source, let function):
            if let shader = try? ShaderRenderer(clock: clock) {
                try? shader.compile(FragmentProgram(librarySource: source, functionName: function))
                built = shader
            } else { built = nil }
        case .video(let file):
            built = VideoRenderer(url: mediaDir.appendingPathComponent(file))
        case .image(let file):
            built = ImageRenderer(url: mediaDir.appendingPathComponent(file))
        }

        guard let built else { return }
        built.attach(to: self)
        let scale = Float(window?.backingScaleFactor ?? 2)
        built.update(viewport: ViewportInfo(
            drawableSize: SIMD2(Float(bounds.width) * scale, Float(bounds.height) * scale),
            scale: scale
        ))
        renderer = built
    }

    private func teardown() {
        renderer?.detach()
        renderer = nil
    }

    // Config lives in the app; direct the user there.
    override var hasConfigureSheet: Bool { false }
    override var configureSheet: NSWindow? { nil }
}
