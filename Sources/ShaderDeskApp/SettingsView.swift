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
                Picker("Target frame rate", selection: $store.settings.targetFPS) {
                    Text("30 fps").tag(30)
                    Text("60 fps").tag(60)
                    Text("120 fps").tag(120)
                }
                Text("Battery and fullscreen power saving arrive in a later phase.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
