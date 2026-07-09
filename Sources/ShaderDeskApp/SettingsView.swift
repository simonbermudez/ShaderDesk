import ServiceManagement
import SwiftUI
import SDCore

struct SettingsView: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var engine: EngineController
    @State private var loginItemError: String?
    @State private var saverMessage: String?

    var body: some View {
        Form {
            Section("General") {
                Toggle("Start wallpaper engine at launch", isOn: $store.settings.startEngineOnLaunch)

                Toggle("Launch ShaderDesk at login", isOn: Binding(
                    get: { store.settings.launchAtLogin },
                    set: { setLaunchAtLogin($0) }
                ))
                if let loginItemError {
                    Text(loginItemError)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            Section("Performance") {
                Picker("Target frame rate (on power)", selection: $store.settings.targetFPS) {
                    Text("30 fps").tag(30)
                    Text("60 fps").tag(60)
                    Text("120 fps").tag(120)
                }
            }

            Section("Power Saving") {
                Toggle("Pause when a fullscreen app covers the display",
                       isOn: $store.settings.power.pauseWhenOccluded)
                Toggle("Pause in Low Power Mode", isOn: $store.settings.power.pauseOnLowPower)
                Toggle("Reduce resolution on battery", isOn: $store.settings.power.retinaHalfOnBattery)
                Picker("Frame rate on battery", selection: $store.settings.power.batteryFPS) {
                    Text("15 fps").tag(15)
                    Text("30 fps").tag(30)
                    Text("60 fps").tag(60)
                }
                LabeledContent("Pause below battery") {
                    Text("\(Int(store.settings.power.lowBatteryPauseThreshold * 100))%")
                }
                Slider(value: $store.settings.power.lowBatteryPauseThreshold, in: 0...0.5, step: 0.05)
            }

            Section("Screensaver") {
                Picker("Start after idle", selection: $store.settings.screensaverIdleMinutes) {
                    Text("Off").tag(0)
                    Text("1 minute").tag(1)
                    Text("5 minutes").tag(5)
                    Text("10 minutes").tag(10)
                    Text("30 minutes").tag(30)
                }
                Button("Preview Screensaver") { engine.idleScreensaver.activate() }
                Text("Uses the wallpaper assigned to all displays. Move the mouse or press a key to exit.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Divider()
                Button("Install System Screensaver…") { installSystemSaver() }
                Text("Also installs a ShaderDesk entry in System Settings › Screen Saver. "
                     + "The in-app screensaver above is recommended on modern macOS.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let saverMessage {
                    Text(saverMessage).font(.caption).foregroundStyle(.orange)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
    }

    /// Copy the bundled .saver into ~/Library/Screen Savers and mirror content.
    private func installSystemSaver() {
        SaverContentMirror.sync(store: store)
        guard let bundled = Bundle.main.url(forResource: "ShaderDeskSaver", withExtension: "saver")
            ?? Bundle.main.resourceURL?.appendingPathComponent("ShaderDeskSaver.saver") else {
            saverMessage = "Screensaver bundle not found in app. Run Scripts/build-saver.sh."
            return
        }
        let dest = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Screen Savers/ShaderDeskSaver.saver")
        do {
            try FileManager.default.createDirectory(
                at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.copyItem(at: bundled, to: dest)
            saverMessage = "Installed. Open System Settings › Screen Saver to select ShaderDesk."
        } catch {
            saverMessage = "Install failed: \(error.localizedDescription)"
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            store.settings.launchAtLogin = enabled
            loginItemError = nil
        } catch {
            // Expected when running the unbundled dev binary.
            loginItemError = "Could not update login item: \(error.localizedDescription)"
        }
    }
}
