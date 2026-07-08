import Foundation

/// How wallpapers are distributed across multiple displays.
public enum MultiDisplayMode: Int, Codable, Sendable, CaseIterable {
    /// The same wallpaper on every display, phase-locked.
    case cloned = 0
    /// A different wallpaper per display.
    case independent = 1
    /// One wallpaper stretched across the union of all displays; each display
    /// renders its viewport slice of the shared virtual canvas.
    case spanned = 2
}
