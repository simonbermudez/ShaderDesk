import AppKit
import Combine
import SDCore
import SDEngine
import SDShaderCompiler

/// The conductor: owns one desktop window + renderer per display, reconciles
/// them against topology changes, and applies the multi-display mode.
@MainActor
final class EngineController: ObservableObject {
    @Published private(set) var isRunning = false
    @Published private(set) var lastError: String?
    @Published private(set) var screenCount = 0

    @Published var mode: MultiDisplayMode = .spanned {
        didSet { if isRunning { applyViewports() } }
    }
    /// Renders the bezel-crossing diagnostic pattern instead of the default shader.
    @Published var useDiagnosticShader = false {
        didSet {
            currentProgram = useDiagnosticShader ? .spanDiagnostic : .default
        }
    }

    /// The shader every display renders (per-display assignments arrive in Phase 4).
    @Published var currentProgram: FragmentProgram = .default {
        didSet { if isRunning { recompileAll() } }
    }

    private struct DisplayUnit {
        let window: DesktopWindow
        let renderer: ShaderRenderer
    }

    private let clock = RenderClock()
    private var units: [String: DisplayUnit] = [:]
    private var topology = ScreenTopology(screens: [])
    private var displayObserver: DisplayObserver?
    private var spaceObserver: (any NSObjectProtocol)?

    init() {
        // Dev flags: --diagnostic renders the bezel-crossing pattern;
        // --shadertoy <file.glsl> translates and renders a ShaderToy shader.
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--diagnostic") {
            useDiagnosticShader = true
            currentProgram = .spanDiagnostic
        }
        if let flagIndex = arguments.firstIndex(of: "--shadertoy"), flagIndex + 1 < arguments.count {
            do {
                let glsl = try String(contentsOfFile: arguments[flagIndex + 1], encoding: .utf8)
                let translated = try ShaderToyTranslator.translate(glsl)
                currentProgram = FragmentProgram(
                    librarySource: translated.mslSource,
                    functionName: translated.functionName
                )
            } catch {
                lastError = error.localizedDescription
            }
        }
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
        lastError = nil
        isRunning = true
        displayObserver = DisplayObserver { [weak self] topology in
            self?.reconcile(topology)
        }
        reconcile(DisplayObserver.currentTopology())
    }

    func stop() {
        displayObserver = nil
        for unit in units.values {
            unit.renderer.detach()
            unit.window.orderOut(nil)
        }
        units = [:]
        topology = ScreenTopology(screens: [])
        screenCount = 0
        isRunning = false
    }

    /// Diff the new topology against live windows: tear down removed displays,
    /// create added ones, resize moved ones — then recompute every viewport
    /// (spanned canvases change whenever any display does).
    private func reconcile(_ newTopology: ScreenTopology) {
        guard isRunning else { return }
        topology = newTopology
        screenCount = newTopology.screens.count
        let alive = Set(newTopology.screens.map(\.id))

        for (id, unit) in units where !alive.contains(id) {
            unit.renderer.detach()
            unit.window.orderOut(nil)
            units.removeValue(forKey: id)
        }

        for screen in newTopology.screens {
            if let unit = units[screen.id] {
                if unit.window.frame != screen.frame {
                    unit.window.setFrame(screen.frame, display: true)
                }
            } else {
                do {
                    let window = DesktopWindow(screenFrame: screen.frame)
                    let renderer = try ShaderRenderer(clock: clock)
                    try renderer.compile(currentProgram)
                    renderer.attach(to: window.contentView!)
                    window.assertDesktopPlacement()
                    units[screen.id] = DisplayUnit(window: window, renderer: renderer)
                } catch {
                    lastError = error.localizedDescription
                }
            }
        }

        applyViewports()
        assertPlacement()
    }

    private func applyViewports() {
        let viewports = CanvasLayout.viewports(for: topology, mode: mode)
        for (id, unit) in units {
            if let viewport = viewports[id] {
                unit.renderer.update(viewport: viewport)
            }
        }
    }

    private func recompileAll() {
        for unit in units.values {
            do {
                try unit.renderer.compile(currentProgram)
            } catch {
                lastError = error.localizedDescription
            }
        }
    }

    private func assertPlacement() {
        for unit in units.values {
            unit.window.assertDesktopPlacement()
        }
    }
}
