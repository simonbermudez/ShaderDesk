import Foundation

/// User settings persisted as JSON (SwiftData deliberately avoided — the
/// sandboxed screensaver reads a mirrored copy of these files).
public struct AppSettings: Codable, Sendable, Equatable {
    public var startEngineOnLaunch: Bool
    public var launchAtLogin: Bool
    public var targetFPS: Int
    public var power: PowerSettings
    /// Minutes of inactivity before the in-app screensaver activates; 0 = off.
    public var screensaverIdleMinutes: Int

    public init(startEngineOnLaunch: Bool = true, launchAtLogin: Bool = false,
                targetFPS: Int = 60, power: PowerSettings = PowerSettings(),
                screensaverIdleMinutes: Int = 0) {
        self.startEngineOnLaunch = startEngineOnLaunch
        self.launchAtLogin = launchAtLogin
        self.targetFPS = targetFPS
        self.power = power
        self.screensaverIdleMinutes = screensaverIdleMinutes
    }

    // Tolerate missing keys when new settings are added.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AppSettings()
        startEngineOnLaunch = try c.decodeIfPresent(Bool.self, forKey: .startEngineOnLaunch)
            ?? defaults.startEngineOnLaunch
        launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? defaults.launchAtLogin
        targetFPS = try c.decodeIfPresent(Int.self, forKey: .targetFPS) ?? defaults.targetFPS
        power = try c.decodeIfPresent(PowerSettings.self, forKey: .power) ?? defaults.power
        screensaverIdleMinutes = try c.decodeIfPresent(Int.self, forKey: .screensaverIdleMinutes)
            ?? defaults.screensaverIdleMinutes
    }
}
