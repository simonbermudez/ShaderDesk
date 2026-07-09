import AppKit
import SDCore

/// Renders a static image in a CALayer with aspect-fill. In spanned mode the
/// layer's `contentsRect` selects this display's slice of the image so one
/// picture stretches across displays. Cross-fades when the image changes.
@MainActor
public final class ImageRenderer: NSObject, WallpaperRenderer {
    private var image: CGImage?
    private var imageLayer = CALayer()
    private var hostView: NSView?
    private var viewport: ViewportInfo = .zero

    public init(url: URL) {
        super.init()
        imageLayer.contentsGravity = .resizeAspectFill
        imageLayer.masksToBounds = true
        setImage(url: url, animated: false)
    }

    public func attach(to host: NSView) {
        detach()
        host.wantsLayer = true
        host.layer?.masksToBounds = true
        imageLayer.frame = host.bounds
        imageLayer.contents = image
        host.layer?.addSublayer(imageLayer)
        hostView = host
        applyContentsRect()
    }

    public func detach() {
        imageLayer.removeFromSuperlayer()
        hostView = nil
    }

    public func setPaused(_ paused: Bool) {}     // static content: nothing to pause

    public func setTargetFPS(_ fps: Int) {}

    public func setContentScale(_ scale: CGFloat) {}

    public func update(viewport: ViewportInfo) {
        self.viewport = viewport
        if let hostView { imageLayer.frame = hostView.bounds }
        applyContentsRect()
    }

    /// Swap the image with an optional cross-fade (used for playlist changes).
    public func setImage(url: URL, animated: Bool = true) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let newImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return }
        image = newImage
        if animated {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.6
            imageLayer.add(fade, forKey: "contents")
        }
        imageLayer.contents = newImage
        applyContentsRect()
    }

    /// In spanned mode, map this display's canvas slice to a sub-rectangle of
    /// the image (normalized 0–1, top-left origin as Core Animation expects).
    private func applyContentsRect() {
        guard viewport.mode == .spanned, viewport.canvasSize.x > 0, viewport.canvasSize.y > 0 else {
            imageLayer.contentsRect = CGRect(x: 0, y: 0, width: 1, height: 1)
            return
        }
        let cw = CGFloat(viewport.canvasSize.x), ch = CGFloat(viewport.canvasSize.y)
        imageLayer.contentsRect = CGRect(
            x: CGFloat(viewport.originInCanvas.x) / cw,
            y: CGFloat(viewport.originInCanvas.y) / ch,
            width: CGFloat(viewport.drawableSize.x) / cw,
            height: CGFloat(viewport.drawableSize.y) / ch
        )
    }
}
