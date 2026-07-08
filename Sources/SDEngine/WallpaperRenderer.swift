import AppKit
import SDCore

/// A wallpaper content renderer. Renderers attach to a host view they are
/// given — the app hosts them in desktop-level windows, the screensaver in the
/// view the system provides. Renderers never create or own windows.
@MainActor
public protocol WallpaperRenderer: AnyObject {
    /// Install this renderer's view/layer tree into `host`, filling it.
    func attach(to host: NSView)
    func detach()

    /// Pause/resume drawing. Paused renderers should approach zero GPU/CPU cost.
    func setPaused(_ paused: Bool)
    /// Preferred frames per second (power policy may lower it).
    func setTargetFPS(_ fps: Int)
    /// Content scale for rendering; 1.0 = non-retina (power saving), screen scale = full quality.
    func setContentScale(_ scale: CGFloat)
    /// The canvas slice this renderer's display covers. Called on attach and on
    /// every topology change (resize, hot-plug, mode switch).
    func update(viewport: ViewportInfo)
}
