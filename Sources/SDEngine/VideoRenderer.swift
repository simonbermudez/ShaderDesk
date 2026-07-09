import AVFoundation
import AppKit
import SDCore

/// Loops a video file with AVPlayerLooper into an AVPlayerLayer.
///
/// Spanned mode: the layer is sized to the whole virtual canvas and offset by
/// the display's origin inside a clipping host, so the same footage stretches
/// seamlessly across displays. A shared player (passed in) keeps displays in
/// sync; otherwise each renderer loops independently.
@MainActor
public final class VideoRenderer: NSObject, WallpaperRenderer {
    private let url: URL
    private let ownsPlayer: Bool
    private let player: AVQueuePlayer
    private var looper: AVPlayerLooper?
    private var playerLayer: AVPlayerLayer?
    private var hostView: NSView?
    private var viewport: ViewportInfo = .zero
    private var paused = false

    /// - Parameter sharedPlayer: pass to sync multiple displays (spanned mode).
    public init(url: URL, sharedPlayer: AVQueuePlayer? = nil) {
        self.url = url
        if let sharedPlayer {
            player = sharedPlayer
            ownsPlayer = false
        } else {
            player = AVQueuePlayer()
            ownsPlayer = true
        }
        super.init()
        player.isMuted = true
        player.actionAtItemEnd = .none
        if ownsPlayer {
            let item = AVPlayerItem(url: url)
            looper = AVPlayerLooper(player: player, templateItem: item)
        }
    }

    public func attach(to host: NSView) {
        detach()
        host.wantsLayer = true
        host.layer?.masksToBounds = true
        let layer = AVPlayerLayer(player: player)
        layer.videoGravity = .resizeAspectFill
        layer.frame = host.bounds
        host.layer?.addSublayer(layer)
        playerLayer = layer
        hostView = host
        layoutLayer()
        if !paused { player.play() }
    }

    public func detach() {
        player.pause()
        playerLayer?.removeFromSuperlayer()
        playerLayer = nil
        hostView = nil
    }

    public func setPaused(_ paused: Bool) {
        self.paused = paused
        // rate = 0 stops decode entirely.
        paused ? player.pause() : player.play()
    }

    public func setTargetFPS(_ fps: Int) {}      // video plays at its own rate

    public func setContentScale(_ scale: CGFloat) {}

    public func update(viewport: ViewportInfo) {
        self.viewport = viewport
        layoutLayer()
    }

    private func layoutLayer() {
        guard let playerLayer, let hostView else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if viewport.mode == .spanned, viewport.canvasSize != .zero {
            // Cover the whole canvas; shift so this display shows its slice.
            let scale = CGFloat(hostView.bounds.width) / CGFloat(max(viewport.drawableSize.x, 1))
            let canvasW = CGFloat(viewport.canvasSize.x) * scale
            let canvasH = CGFloat(viewport.canvasSize.y) * scale
            let originX = CGFloat(viewport.originInCanvas.x) * scale
            let originY = CGFloat(viewport.originInCanvas.y) * scale
            // Canvas origin is top-left; layer coords are bottom-left.
            playerLayer.frame = CGRect(
                x: -originX,
                y: hostView.bounds.height - canvasH + originY,
                width: canvasW, height: canvasH
            )
        } else {
            playerLayer.frame = hostView.bounds
        }
        CATransaction.commit()
    }
}
