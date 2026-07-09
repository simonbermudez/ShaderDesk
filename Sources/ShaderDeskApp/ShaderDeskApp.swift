import SwiftUI
import SDCore

/// Engine startup hangs off app launch, NOT the main window appearing — the
/// window may never open (menu-bar-only session, state restoration skipped
/// after a crash) and the wallpaper must still come up.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static var onLaunch: (@MainActor () -> Void)?

    nonisolated func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            AppDelegate.onLaunch?()
        }
    }
}

@main
struct ShaderDeskApp: App {
    @StateObject private var engine: EngineController
    @StateObject private var store: LibraryStore
    @StateObject private var thumbnails: ThumbnailStore
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        let store = LibraryStore()
        let engine = EngineController(store: store)
        _store = StateObject(wrappedValue: store)
        _engine = StateObject(wrappedValue: engine)
        _thumbnails = StateObject(wrappedValue: ThumbnailStore(store: store))
        AppDelegate.onLaunch = {
            if store.settings.startEngineOnLaunch {
                engine.start()
            }
            // Dev flag: --screensaver activates the idle screensaver immediately.
            if ProcessInfo.processInfo.arguments.contains("--screensaver") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    engine.idleScreensaver.activate()
                }
            }
        }
    }

    var body: some Scene {
        Window("ShaderDesk", id: "main") {
            MainWindow()
                .environmentObject(engine)
                .environmentObject(store)
                .environmentObject(thumbnails)
        }
        // State restoration skips re-presenting windows after an unclean exit;
        // a wallpaper app whose whole UI hangs off this window must force it.
        .defaultLaunchBehavior(.presented)

        WindowGroup("Shader Editor", id: "editor", for: UUID.self) { $itemID in
            if let itemID {
                EditorLauncher(itemID: itemID)
                    .environmentObject(engine)
                    .environmentObject(store)
            }
        }

        MenuBarExtra("ShaderDesk", systemImage: "sparkles.tv") {
            MenuBarContent()
                .environmentObject(engine)
                .environmentObject(store)
        }
    }
}

struct MainWindow: View {
    enum Section: String, CaseIterable, Identifiable {
        case wallpapers = "Wallpapers"
        case playlists = "Playlists"
        case displays = "Displays"
        case settings = "Settings"
        var id: String { rawValue }
        var icon: String {
            switch self {
            case .wallpapers: "photo.on.rectangle.angled"
            case .playlists: "play.square.stack"
            case .displays: "display.2"
            case .settings: "gearshape"
            }
        }
    }

    @State private var selection: Section = .wallpapers
    @EnvironmentObject private var engine: EngineController
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.openWindow) private var openWindow

    /// Dev flags: --edit-template / --edit-broken open the editor on a fresh
    /// template (the broken variant carries a deliberate type error).
    private func handleEditorDevFlags() {
        let arguments = ProcessInfo.processInfo.arguments
        let broken = arguments.contains("--edit-broken")
        guard broken || arguments.contains("--edit-template") else { return }
        let source = ShaderTemplates.shadertoy
            + (broken ? "\n// broken on purpose\nfloat oops = vec2(1.0);\n" : "")
        if let item = try? store.importShader(
            name: broken ? "Broken Test" : "Template Test",
            source: source, language: .shadertoy
        ) {
            openWindow(id: "editor", value: item.id)
        }
    }

    var body: some View {
        NavigationSplitView {
            List(Section.allCases, selection: $selection) { section in
                Label(section.rawValue, systemImage: section.icon).tag(section)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
            .task { handleEditorDevFlags() }
        } detail: {
            switch selection {
            case .wallpapers: LibraryView()
            case .playlists: PlaylistsView()
            case .displays: DisplaysView()
            case .settings: SettingsView()
            }
        }
        .frame(minWidth: 720, minHeight: 480)
        .toolbar {
            ToolbarItem(placement: .status) {
                if let error = engine.lastError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                        .help(error)
                }
            }
            ToolbarItem {
                Button {
                    engine.isRunning ? engine.stop() : engine.start()
                } label: {
                    Label(engine.isRunning ? "Stop" : "Start",
                          systemImage: engine.isRunning ? "stop.fill" : "play.fill")
                }
                .help(engine.isRunning ? "Stop the wallpaper engine" : "Start the wallpaper engine")
            }
        }
    }
}

/// Bridges the editor window's UUID payload to an EditorState (created once).
struct EditorLauncher: View {
    let itemID: UUID
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var engine: EngineController
    @State private var state: EditorState?

    var body: some View {
        Group {
            if let state {
                EditorWindow(state: state)
            } else {
                ContentUnavailableView("Shader Not Found", systemImage: "questionmark.circle")
                    .frame(minWidth: 400, minHeight: 300)
            }
        }
        .onAppear {
            if state == nil {
                state = EditorState(itemID: itemID, store: store, engine: engine)
            }
        }
    }
}

struct MenuBarContent: View {
    @EnvironmentObject private var engine: EngineController
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if engine.isRunning {
            Button(engine.isPaused ? "Resume" : "Pause") {
                engine.setPaused(!engine.isPaused)
            }
            .keyboardShortcut("p")
            Button("Next Wallpaper") { engine.nextWallpaper() }
                .keyboardShortcut("n")
            Button("Stop Wallpaper") { engine.stop() }
        } else {
            Button("Start Wallpaper") { engine.start() }
                .keyboardShortcut("s")
        }

        Divider()

        Picker("Mode", selection: $store.assignments.mode) {
            Text("Cloned").tag(MultiDisplayMode.cloned)
            Text("Per Display").tag(MultiDisplayMode.independent)
            Text("Spanned").tag(MultiDisplayMode.spanned)
        }

        Menu("Wallpaper") {
            ForEach(store.items.filter { $0.kind == .shader }) { item in
                Button {
                    store.assignments.globalItem = item.id
                } label: {
                    if store.assignments.globalItem == item.id {
                        Label(item.name, systemImage: "checkmark")
                    } else {
                        Text(item.name)
                    }
                }
            }
        }

        Divider()

        Button("Open ShaderDesk…") {
            NSApp.activate(ignoringOtherApps: true)
            openWindow(id: "main")
        }
        Button("Quit ShaderDesk") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
