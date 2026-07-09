import AppKit
import Combine
import Foundation
import IOKit.ps
import SDCore

/// Publishes a `PowerState` assembled from battery, Low Power Mode, screen
/// lock, and display sleep signals.
@MainActor
final class PowerMonitor: ObservableObject {
    @Published private(set) var state = PowerState()

    // Removed in nonisolated deinit; CFRunLoop source removal is thread-safe.
    private nonisolated(unsafe) var runLoopSource: CFRunLoopSource?
    private var observers: [any NSObjectProtocol] = []

    init() {
        refreshBattery()
        state.lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled

        // Battery / power source changes.
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            let monitor = Unmanaged<PowerMonitor>.fromOpaque(ctx).takeUnretainedValue()
            Task { @MainActor in monitor.refreshBattery() }
        }, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
            runLoopSource = source
        }

        // Low Power Mode.
        observe(NSNotification.Name.NSProcessInfoPowerStateDidChange, from: .default) { [weak self] in
            self?.state.lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        }

        // Screen lock/unlock (distributed notifications).
        observe(.init("com.apple.screenIsLocked"), from: .distributed) { [weak self] in
            self?.state.screenLocked = true
        }
        observe(.init("com.apple.screenIsUnlocked"), from: .distributed) { [weak self] in
            self?.state.screenLocked = false
        }

        // Display sleep/wake.
        let ws = NSWorkspace.shared.notificationCenter
        observe(NSWorkspace.screensDidSleepNotification, from: .workspace(ws)) { [weak self] in
            self?.state.screensAsleep = true
        }
        observe(NSWorkspace.screensDidWakeNotification, from: .workspace(ws)) { [weak self] in
            self?.state.screensAsleep = false
        }
    }

    deinit {
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .defaultMode)
        }
    }

    private enum Center {
        case `default`, distributed, workspace(NotificationCenter)
    }

    private func observe(_ name: Notification.Name, from center: Center, _ handler: @escaping () -> Void) {
        let block: (Notification) -> Void = { _ in MainActor.assumeIsolated { handler() } }
        let token: any NSObjectProtocol
        switch center {
        case .default:
            token = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main, using: block)
        case .distributed:
            token = DistributedNotificationCenter.default().addObserver(
                forName: name, object: nil, queue: .main, using: block)
        case .workspace(let nc):
            token = nc.addObserver(forName: name, object: nil, queue: .main, using: block)
        }
        observers.append(token)
    }

    private func refreshBattery() {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef],
              let first = sources.first,
              let desc = IOPSGetPowerSourceDescription(blob, first)?.takeUnretainedValue() as? [String: Any]
        else {
            // Desktop Mac with no battery: treat as AC.
            state.onBattery = false
            state.batteryFraction = 1
            return
        }
        let powerState = desc[kIOPSPowerSourceStateKey] as? String
        state.onBattery = powerState == kIOPSBatteryPowerValue
        if let capacity = desc[kIOPSCurrentCapacityKey] as? Int,
           let max = desc[kIOPSMaxCapacityKey] as? Int, max > 0 {
            state.batteryFraction = Double(capacity) / Double(max)
        } else {
            state.batteryFraction = 1
        }
    }
}
