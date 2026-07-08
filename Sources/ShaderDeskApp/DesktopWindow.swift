import AppKit

/// A borderless window living in the desktop window band: above the system
/// wallpaper, below the desktop icons. Clicks pass through to the desktop.
final class DesktopWindow: NSWindow {
    /// The desktop wallpaper band. Ordering front within the band puts us above
    /// the system wallpaper (including WallpaperAgent's video wallpapers) while
    /// staying under Finder's icon window.
    static var desktopLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
    /// Fallback if a macOS update reorders the band: just under the icons.
    static var belowIconsLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) - 1)

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(screenFrame: NSRect) {
        super.init(
            contentRect: screenFrame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        level = Self.desktopLevel
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        ignoresMouseEvents = true
        isOpaque = true
        backgroundColor = .black
        hasShadow = false
        animationBehavior = .none
        isExcludedFromWindowsMenu = true
        isReleasedWhenClosed = false
        isMovable = false
        setFrame(screenFrame, display: true)
    }

    /// Idempotent; call after space switches and display reconfiguration to
    /// guard against WindowServer reshuffles.
    func assertDesktopPlacement() {
        if level != Self.desktopLevel { level = Self.desktopLevel }
        orderFront(nil)
    }
}
