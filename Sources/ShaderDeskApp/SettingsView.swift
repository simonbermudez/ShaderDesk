import ServiceManagement
import SwiftUI
import SDCore

struct SettingsView: View {
    @EnvironmentObject private var store: LibraryStore
    @State private var loginItemError: String?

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
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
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
