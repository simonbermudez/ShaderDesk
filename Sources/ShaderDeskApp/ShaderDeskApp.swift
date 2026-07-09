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
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        let store = LibraryStore()
        let engine = EngineController(store: store)
        _store = StateObject(wrappedValue: store)
        _engine = StateObject(wrappedValue: engine)
        AppDelegate.onLaunch = {
            if store.settings.startEngineOnLaunch {
                engine.start()
            }
        }
    }

    var body: some Scene {
        Window("ShaderDesk", id: "main") {
            MainWindow()
                .environmentObject(engine)
                .environmentObject(store)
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

    var body: some View {
        NavigationSplitView {
            List(Section.allCases, selection: $selection) { section in
                Label(section.rawValue, systemImage: section.icon).tag(section)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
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
