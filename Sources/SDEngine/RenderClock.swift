import QuartzCore

/// Master wallpaper clock shared by every display's renderer so that cloned and
/// spanned wallpapers stay phase-locked at screen bezels.
///
/// Pausing freezes time; resuming continues from where it stopped rather than
/// jumping forward, so animation picks up seamlessly after a fullscreen app or
/// screen lock ends.
@MainActor
public final class RenderClock {
    public private(set) var isPaused = false

    /// Accumulated running time up to the last pause.
    private var accumulated: TimeInterval = 0
    /// Host time at the last resume; nil while paused.
    private var resumedAt: TimeInterval? = CACurrentMediaTime()

    public init() {}

    /// Seconds of un-paused wallpaper time since creation.
    public var currentTime: TimeInterval {
        accumulated + (resumedAt.map { CACurrentMediaTime() - $0 } ?? 0)
    }

    public func pause() {
        guard let resumedAt else { return }
        accumulated += CACurrentMediaTime() - resumedAt
        self.resumedAt = nil
        isPaused = true
    }

    public func resume() {
        guard resumedAt == nil else { return }
        resumedAt = CACurrentMediaTime()
        isPaused = false
    }
}
