import AppKit
import Combine
import SDCore
import SDEngine
import SDShaderCompiler

/// The conductor: owns one desktop window + renderer per display, reconciles
/// them against topology changes, and renders whatever the library's
/// assignments say each display should show.
@MainActor
final class EngineController: ObservableObject {
    @Published private(set) var isRunning = false
    @Published private(set) var isPaused = false
    @Published private(set) var lastError: String?
    @Published private(set) var topology = ScreenTopology(screens: [])

    let store: LibraryStore

    private struct DisplayUnit {
        let window: DesktopWindow
        let renderer: ShaderRenderer
        var itemID: UUID?
    }

    private let clock = RenderClock()
    private var units: [String: DisplayUnit] = [:]
    private var displayObserver: DisplayObserver?
    private var spaceObserver: (any NSObjectProtocol)?
    private var storeSinks: Set<AnyCancellable> = []
    private(set) var playlistScheduler: PlaylistScheduler?
    /// Compiled program cache keyed by item id (translation isn't free).
    private var programCache: [UUID: FragmentProgram] = [:]

    init(store: LibraryStore) {
        self.store = store

        // Dev flag: --shadertoy <file.glsl> imports and assigns a ShaderToy shader.
        let arguments = ProcessInfo.processInfo.arguments
        if let flagIndex = arguments.firstIndex(of: "--shadertoy"), flagIndex + 1 < arguments.count {
            do {
                let path = arguments[flagIndex + 1]
                let glsl = try String(contentsOfFile: path, encoding: .utf8)
                let name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
                let item = try store.importShader(name: name, source: glsl, language: .shadertoy)
                store.assignments.globalItem = item.id
            } catch {
                lastError = error.localizedDescription
            }
        }

        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.assertPlacement() }
        }

        // Re-render when assignments or playlist positions change. Async
        // delivery (next runloop turn) so a publish can never re-enter
        // applyAssignments mid-iteration.
        store.$assignments
            .dropFirst()
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.applyAssignments() }
            .store(in: &storeSinks)
        store.$playlistStates
            .dropFirst()
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.applyAssignments() }
            .store(in: &storeSinks)

        playlistScheduler = PlaylistScheduler(store: store)
    }

    func nextWallpaper() {
        playlistScheduler?.advanceAssigned()
    }

    // MARK: - Lifecycle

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
        isRunning = false
    }

    func setPaused(_ paused: Bool) {
        isPaused = paused
        paused ? clock.pause() : clock.resume()
        for unit in units.values {
            unit.renderer.setPaused(paused)
        }
    }

    // MARK: - Reconciliation

    private func reconcile(_ newTopology: ScreenTopology) {
        guard isRunning else { return }
        topology = newTopology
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
                    renderer.attach(to: window.contentView!)
                    renderer.setPaused(isPaused)
                    window.assertDesktopPlacement()
                    units[screen.id] = DisplayUnit(window: window, renderer: renderer, itemID: nil)
                } catch {
                    lastError = error.localizedDescription
                }
            }
        }

        applyAssignments()
        assertPlacement()
    }

    /// Give every display the program its assignment resolves to, and the
    /// viewport for the current mode.
    private func applyAssignments() {
        guard isRunning else { return }
        let viewports = CanvasLayout.viewports(for: topology, mode: store.assignments.mode)
        lastError = nil

        for (displayID, var unit) in units {
            // Assignment refs resolve through playlists to a concrete item.
            let itemID = store.resolveWallpaper(store.assignments.item(forDisplay: displayID))
                ?? WallpaperItem.builtinAurora.id
            if unit.itemID != itemID {
                do {
                    try unit.renderer.compile(program(for: itemID))
                    unit.itemID = itemID
                    units[displayID] = unit
                } catch {
                    lastError = error.localizedDescription
                }
            }
            if let viewport = viewports[displayID] {
                unit.renderer.update(viewport: viewport)
            }
        }
    }

    private func program(for itemID: UUID) throws -> FragmentProgram {
        if let cached = programCache[itemID] { return cached }
        guard let item = store.item(withID: itemID) else {
            throw ShaderCompileError(diagnostics: [], log: "Wallpaper not found in library")
        }
        let program = try resolveProgram(item)
        programCache[itemID] = program
        return program
    }

    private func resolveProgram(_ item: WallpaperItem) throws -> FragmentProgram {
        switch item.source {
        case "builtin:aurora":
            return .default
        case "builtin:span-diagnostic":
            return .spanDiagnostic
        default:
            break
        }
        guard item.kind == .shader else {
            // Video/image/web renderers arrive in Phase 7; shaders only for now.
            throw ShaderCompileError(
                diagnostics: [],
                log: "\(item.kind.rawValue) wallpapers aren't supported yet"
            )
        }
        let source = try String(contentsOf: store.shaderSourceURL(for: item), encoding: .utf8)
        switch item.language ?? .shadertoy {
        case .shadertoy:
            let out = try ShaderToyTranslator.translate(source)
            return FragmentProgram(librarySource: out.mslSource, functionName: out.functionName)
        case .msl:
            return FragmentProgram(msl: source)
        }
    }

    /// Called when a shader item's source changed (editor save): recompile users.
    func invalidateProgram(for itemID: UUID) {
        programCache.removeValue(forKey: itemID)
        for (displayID, var unit) in units where unit.itemID == itemID {
            unit.itemID = nil
            units[displayID] = unit
        }
        applyAssignments()
    }

    private func assertPlacement() {
        for unit in units.values {
            unit.window.assertDesktopPlacement()
        }
    }
}
