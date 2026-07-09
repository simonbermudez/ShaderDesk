import AppKit
import SDCore
import WebKit

/// Renders a web page as a wallpaper via WKWebView. On pause it snapshots the
/// current frame and suspends media/timers so a hidden or battery-throttled
/// display costs nothing. (Excluded from the screensaver target.)
@MainActor
public final class WebRenderer: NSObject, WallpaperRenderer {
    private let url: URL
    private var webView: WKWebView?
    private var snapshotView: NSImageView?
    private var hostView: NSView?

    public init(url: URL) {
        self.url = url
        super.init()
    }

    public func attach(to host: NSView) {
        detach()
        host.wantsLayer = true

        let config = WKWebViewConfiguration()
        config.mediaTypesRequiringUserActionForPlayback = []
        config.suppressesIncrementalRendering = false
        let webView = WKWebView(frame: host.bounds, configuration: config)
        webView.autoresizingMask = [.width, .height]
        webView.setValue(false, forKey: "drawsBackground") // transparent so nothing flashes white
        if #available(macOS 14.0, *) {
            webView.isInspectable = false
        }
        host.addSubview(webView)
        webView.load(URLRequest(url: url))
        self.webView = webView
        hostView = host
    }

    public func detach() {
        webView?.stopLoading()
        webView?.removeFromSuperview()
        webView = nil
        snapshotView?.removeFromSuperview()
        snapshotView = nil
        hostView = nil
    }

    public func setPaused(_ paused: Bool) {
        guard let webView else { return }
        if paused {
            webView.takeSnapshot(with: nil) { [weak self] image, _ in
                MainActor.assumeIsolated {
                    guard let self, let image, let host = self.hostView else { return }
                    let iv = NSImageView(frame: host.bounds)
                    iv.image = image
                    iv.imageScaling = .scaleAxesIndependently
                    iv.autoresizingMask = [.width, .height]
                    host.addSubview(iv)
                    self.snapshotView = iv
                    webView.isHidden = true
                }
            }
            webView.pauseAllMediaPlayback { }
        } else {
            snapshotView?.removeFromSuperview()
            snapshotView = nil
            webView.isHidden = false
            webView.setAllMediaPlaybackSuspended(false) { }
        }
    }

    public func setTargetFPS(_ fps: Int) {}

    public func setContentScale(_ scale: CGFloat) {}

    public func update(viewport: ViewportInfo) {
        // WKWebView fills the host; spanned web wallpapers aren't sliced (a page
        // isn't a fixed-size canvas), so every display shows the full page.
    }
}
