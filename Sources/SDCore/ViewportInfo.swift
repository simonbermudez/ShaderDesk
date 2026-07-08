import Foundation

/// The slice of the virtual wallpaper canvas that one display renders.
///
/// All values are in pixels. In `.cloned` and `.independent` modes the canvas
/// equals the display's own drawable size and the origin is zero; in
/// `.spanned` mode the canvas is the union of all displays and each display
/// renders from its own origin.
public struct ViewportInfo: Equatable, Sendable {
    /// This display's drawable size in pixels.
    public var drawableSize: SIMD2<Float>
    /// Backing scale factor actually used for rendering (retina toggle may lower it).
    public var scale: Float
    /// Full virtual canvas size in pixels.
    public var canvasSize: SIMD2<Float>
    /// This display's top-left origin within the canvas, in pixels (top-left convention).
    public var originInCanvas: SIMD2<Float>
    /// Canvas pixels per drawable pixel. 1 except in mixed-DPI spanned setups,
    /// where the canvas is laid out at the densest display's scale and less
    /// dense displays sample it more coarsely.
    public var canvasScaleRatio: Float
    public var displayIndex: Int
    public var displayCount: Int
    public var mode: MultiDisplayMode

    public init(
        drawableSize: SIMD2<Float>,
        scale: Float,
        canvasSize: SIMD2<Float>? = nil,
        originInCanvas: SIMD2<Float> = .zero,
        canvasScaleRatio: Float = 1,
        displayIndex: Int = 0,
        displayCount: Int = 1,
        mode: MultiDisplayMode = .independent
    ) {
        self.drawableSize = drawableSize
        self.scale = scale
        self.canvasSize = canvasSize ?? drawableSize
        self.originInCanvas = originInCanvas
        self.canvasScaleRatio = canvasScaleRatio
        self.displayIndex = displayIndex
        self.displayCount = displayCount
        self.mode = mode
    }

    public static let zero = ViewportInfo(drawableSize: .zero, scale: 1)
}
