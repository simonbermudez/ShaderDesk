import CoreGraphics
// CGDisplayCreateUUIDFromDisplayID is surfaced to Swift via ColorSync, not CoreGraphics.
import ColorSync

/// Stable display keys that survive unplug/replug, port changes, and
/// resolution changes. Wallpaper assignments are persisted against these.
public enum DisplayIdentity {
    public static func uuidString(for displayID: CGDirectDisplayID) -> String {
        if let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue(),
           let string = CFUUIDCreateString(nil, uuid) {
            return string as String
        }
        // Virtual displays can lack a UUID; fall back to hardware numbers.
        return "display-v\(CGDisplayVendorNumber(displayID))"
            + "-m\(CGDisplayModelNumber(displayID))"
            + "-s\(CGDisplaySerialNumber(displayID))"
    }
}
