import SwiftUI

@main
struct ShaderDeskApp: App {
    @StateObject private var engine = EngineController()

    var body: some Scene {
        Window("ShaderDesk", id: "main") {
            ContentView()
                .environmentObject(engine)
        }
        .windowResizability(.contentSize)
    }
}

struct ContentView: View {
    @EnvironmentObject private var engine: EngineController

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "sparkles.tv")
                .font(.system(size: 40))
                .foregroundStyle(.tint)
            Text("ShaderDesk")
                .font(.title.bold())
            Text(engine.isRunning
                 ? "Shader wallpaper is running on your desktop."
                 : "Wallpaper engine is stopped.")
                .foregroundStyle(.secondary)

            if let error = engine.lastError {
                Text(error)
                    .font(.callout)
                    .foregroundStyle(.red)
            }

            Button(engine.isRunning ? "Stop Wallpaper" : "Start Wallpaper") {
                engine.isRunning ? engine.stop() : engine.start()
            }
            .keyboardShortcut(.defaultAction)
        }
        .padding(32)
        .frame(minWidth: 360)
        .task { engine.start() }
    }
}
