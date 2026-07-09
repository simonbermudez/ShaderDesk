import Foundation

/// System power/visibility signals that affect rendering. Pure value type.
public struct PowerState: Equatable, Sendable {
    public var onBattery: Bool
    public var batteryFraction: Double   // 0…1, 1 when on AC/unknown
    public var lowPowerMode: Bool
    public var screenLocked: Bool
    public var screensAsleep: Bool

    public init(onBattery: Bool = false, batteryFraction: Double = 1,
                lowPowerMode: Bool = false, screenLocked: Bool = false,
                screensAsleep: Bool = false) {
        self.onBattery = onBattery
        self.batteryFraction = batteryFraction
        self.lowPowerMode = lowPowerMode
        self.screenLocked = screenLocked
        self.screensAsleep = screensAsleep
    }
}

/// User-tunable power preferences.
public struct PowerSettings: Equatable, Sendable, Codable {
    public var pauseWhenOccluded: Bool
    public var pauseOnLowPower: Bool
    public var lowBatteryPauseThreshold: Double   // fraction; pause below this on battery
    public var batteryFPS: Int
    public var acFPS: Int
    /// Halve drawable size to cut GPU cost (default on for weaker GPUs).
    public var retinaHalfOnBattery: Bool

    public init(pauseWhenOccluded: Bool = true, pauseOnLowPower: Bool = true,
                lowBatteryPauseThreshold: Double = 0.2, batteryFPS: Int = 30,
                acFPS: Int = 60, retinaHalfOnBattery: Bool = true) {
        self.pauseWhenOccluded = pauseWhenOccluded
        self.pauseOnLowPower = pauseOnLowPower
        self.lowBatteryPauseThreshold = lowBatteryPauseThreshold
        self.batteryFPS = batteryFPS
        self.acFPS = acFPS
        self.retinaHalfOnBattery = retinaHalfOnBattery
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = PowerSettings()
        pauseWhenOccluded = try c.decodeIfPresent(Bool.self, forKey: .pauseWhenOccluded) ?? d.pauseWhenOccluded
        pauseOnLowPower = try c.decodeIfPresent(Bool.self, forKey: .pauseOnLowPower) ?? d.pauseOnLowPower
        lowBatteryPauseThreshold = try c.decodeIfPresent(Double.self, forKey: .lowBatteryPauseThreshold)
            ?? d.lowBatteryPauseThreshold
        batteryFPS = try c.decodeIfPresent(Int.self, forKey: .batteryFPS) ?? d.batteryFPS
        acFPS = try c.decodeIfPresent(Int.self, forKey: .acFPS) ?? d.acFPS
        retinaHalfOnBattery = try c.decodeIfPresent(Bool.self, forKey: .retinaHalfOnBattery)
            ?? d.retinaHalfOnBattery
    }
}

/// What a display's renderer should do this moment.
public struct RenderDirective: Equatable, Sendable {
    public var paused: Bool
    public var fps: Int
    /// Multiplier on the native backing scale (1 = full retina, 0.5 = half).
    public var scale: Double

    public init(paused: Bool, fps: Int, scale: Double) {
        self.paused = paused
        self.fps = fps
        self.scale = scale
    }
}

/// Pure decision function: (state, per-display occlusion, settings) → directive.
/// Unit-tested; all the OS signal plumbing lives in the app target.
public enum PowerPolicy {
    public static func directive(
        state: PowerState,
        occluded: Bool,
        settings: PowerSettings
    ) -> RenderDirective {
        // Hard pauses — approach zero GPU.
        if state.screensAsleep || state.screenLocked {
            return RenderDirective(paused: true, fps: 1, scale: 1)
        }
        if settings.pauseWhenOccluded && occluded {
            return RenderDirective(paused: true, fps: 1, scale: 1)
        }
        if settings.pauseOnLowPower && state.lowPowerMode {
            return RenderDirective(paused: true, fps: 1, scale: 1)
        }
        if state.onBattery && state.batteryFraction < settings.lowBatteryPauseThreshold {
            return RenderDirective(paused: true, fps: 1, scale: 1)
        }

        // Throttle on battery.
        if state.onBattery {
            return RenderDirective(
                paused: false,
                fps: settings.batteryFPS,
                scale: settings.retinaHalfOnBattery ? 0.5 : 1
            )
        }
        return RenderDirective(paused: false, fps: settings.acFPS, scale: 1)
    }
}
