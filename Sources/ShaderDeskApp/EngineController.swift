import AppKit
import AVFoundation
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

    private final class DisplayUnit {
        let window: DesktopWindow
        var renderer: (any WallpaperRenderer)?
        /// The item currently rendered, and whether the renderer type matches it.
        var itemID: UUID?
        var kind: WallpaperKind?
        var occluded = false

        init(window: DesktopWindow) { self.window = window }
    }

    private let clock = RenderClock()
    private var units: [String: DisplayUnit] = [:]
    /// Shared looping player for spanned video, keyed by item id.
    private var sharedVideoPlayers: [UUID: AVQueuePlayer] = [:]
    private let powerMonitor = PowerMonitor()
    private let occlusionMonitor = OcclusionMonitor()
    private var powerSink: AnyCancellable?
    private(set) var idleScreensaver: IdleScreensaver!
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

        // Keep the screensaver's sandbox container in sync with the active
        // wallpaper (debounced so shader edits don't thrash the disk).
        store.$assignments
            .removeDuplicates()
            .debounce(for: .seconds(1), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                SaverContentMirror.sync(store: self.store)
            }
            .store(in: &storeSinks)

        playlistScheduler = PlaylistScheduler(store: store)

        // Recompute render directives whenever power state or settings change.
        powerSink = powerMonitor.$state
            .removeDuplicates()
            .sink { [weak self] _ in self?.applyPowerDirectives() }
        store.$settings
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] _ in self?.applyPowerDirectives() }
            .store(in: &storeSinks)

        occlusionMonitor.onChange = { [weak self] occludedIDs in
            guard let self else { return }
            var changed = false
            for (id, unit) in self.units {
                let occluded = occludedIDs.contains(id)
                if unit.occluded != occluded { unit.occluded = occluded; changed = true }
            }
            if changed { self.applyPowerDirectives() }
        }

        idleScreensaver = IdleScreensaver(store: store) { [weak self] item in
            guard let self else { throw ShaderCompileError(diagnostics: [], log: "engine gone") }
            return try self.makeRenderer(for: item, mode: .independent)
        }
        syncIdleScreensaver()
        store.$settings
            .map(\.screensaverIdleMinutes)
            .removeDuplicates()
            .sink { [weak self] _ in self?.syncIdleScreensaver() }
            .store(in: &storeSinks)
    }

    private func syncIdleScreensaver() {
        idleScreensaver.idleSeconds = TimeInterval(store.settings.screensaverIdleMinutes) * 60
    }

    var currentPowerState: PowerState { powerMonitor.state }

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
            unit.renderer?.detach()
            unit.window.orderOut(nil)
        }
        units = [:]
        sharedVideoPlayers = [:]
        topology = ScreenTopology(screens: [])
        isRunning = false
    }

    /// Manual pause from the menu bar overrides the power policy.
    func setPaused(_ paused: Bool) {
        isPaused = paused
        applyPowerDirectives()
    }

    /// Apply the power policy to every display. The shared clock is paused only
    /// when every display is paused, so one occluded display doesn't freeze
    /// animation on the others.
    private func applyPowerDirectives() {
        guard isRunning else { return }
        var settings = store.settings.power
        settings.acFPS = store.settings.targetFPS
        let state = powerMonitor.state

        var allPaused = true
        for unit in units.values {
            let directive: RenderDirective
            if isPaused {
                directive = RenderDirective(paused: true, fps: 1, scale: 1)
            } else {
                directive = PowerPolicy.directive(
                    state: state, occluded: unit.occluded, settings: settings
                )
            }
            unit.renderer?.setPaused(directive.paused)
            unit.renderer?.setTargetFPS(directive.fps)
            unit.renderer?.setContentScale(directive.scale * unit.window.backingScaleFactor)
            allPaused = allPaused && directive.paused
        }
        allPaused ? clock.pause() : clock.resume()
    }

    // MARK: - Reconciliation

    private func reconcile(_ newTopology: ScreenTopology) {
        guard isRunning else { return }
        topology = newTopology
        let alive = Set(newTopology.screens.map(\.id))

        for (id, unit) in units where !alive.contains(id) {
            unit.renderer?.detach()
            unit.window.orderOut(nil)
            units.removeValue(forKey: id)
        }

        for screen in newTopology.screens {
            if let unit = units[screen.id] {
                if unit.window.frame != screen.frame {
                    unit.window.setFrame(screen.frame, display: true)
                }
            } else {
                let window = DesktopWindow(screenFrame: screen.frame)
                window.assertDesktopPlacement()
                units[screen.id] = DisplayUnit(window: window)
            }
        }

        occlusionMonitor.updateTopology(newTopology)
        applyAssignments()
        applyPowerDirectives()
        assertPlacement()
    }

    /// Give every display the renderer + viewport its assignment resolves to.
    private func applyAssignments() {
        guard isRunning else { return }
        let mode = store.assignments.mode
        let viewports = CanvasLayout.viewports(for: topology, mode: mode)
        lastError = nil

        // Spanned video shares one player across displays; forget stale ones.
        let resolvedIDs = Set(units.keys.compactMap { displayID in
            store.resolveWallpaper(store.assignments.item(forDisplay: displayID))
        })
        sharedVideoPlayers = sharedVideoPlayers.filter { resolvedIDs.contains($0.key) }

        for (displayID, unit) in units {
            let itemID = store.resolveWallpaper(store.assignments.item(forDisplay: displayID))
                ?? WallpaperItem.builtinAurora.id
            guard let item = store.item(withID: itemID) else { continue }

            // Rebuild the renderer if the item (or its kind) changed.
            if unit.itemID != itemID {
                do {
                    let renderer = try makeRenderer(for: item, mode: mode)
                    unit.renderer?.detach()
                    renderer.attach(to: unit.window.contentView!)
                    renderer.setPaused(isPaused)
                    unit.renderer = renderer
                    unit.itemID = itemID
                    unit.kind = item.kind
                } catch {
                    lastError = error.localizedDescription
                }
            }
            if let viewport = viewports[displayID] {
                unit.renderer?.update(viewport: viewport)
            }
        }
        // Newly built renderers need their power directive (fps/scale/pause).
        applyPowerDirectives()
    }

    /// Build the right renderer for an item's kind.
    private func makeRenderer(for item: WallpaperItem, mode: MultiDisplayMode) throws -> any WallpaperRenderer {
        switch item.kind {
        case .shader:
            let renderer = try ShaderRenderer(clock: clock)
            try renderer.compile(program(for: item.id))
            return renderer

        case .video:
            let url = store.mediaFileURL(for: item)
            if mode == .spanned {
                let shared = sharedVideoPlayers[item.id] ?? {
                    let player = AVQueuePlayer()
                    player.isMuted = true
                    _ = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
                    sharedVideoPlayers[item.id] = player
                    return player
                }()
                return VideoRenderer(url: url, sharedPlayer: shared)
            }
            return VideoRenderer(url: url)

        case .image:
            return ImageRenderer(url: store.mediaFileURL(for: item))

        case .web:
            guard let url = URL(string: item.source) else {
                throw ShaderCompileError(diagnostics: [], log: "Invalid web URL")
            }
            return WebRenderer(url: url)
        }
    }

    private func program(for itemID: UUID) throws -> FragmentProgram {
        if let cached = programCache[itemID] { return cached }
        guard let item = store.item(withID: itemID) else {
            throw ShaderCompileError(diagnostics: [], log: "Wallpaper not found in library")
        }
        let program = try ProgramResolver.program(for: item, store: store)
        programCache[itemID] = program
        return program
    }

    /// Called when a shader item's source changed (editor save): recompile users.
    func invalidateProgram(for itemID: UUID) {
        programCache.removeValue(forKey: itemID)
        for unit in units.values where unit.itemID == itemID {
            unit.itemID = nil   // force rebuild on next apply
        }
        applyAssignments()
    }

    private func assertPlacement() {
        for unit in units.values {
            unit.window.assertDesktopPlacement()
        }
    }
}
