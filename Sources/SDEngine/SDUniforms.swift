import Foundation
import SDCore

/// The uniform contract shared by every ShaderDesk shader, in Swift, MSL
/// (`BuiltinShaders.mslHeader`) and the GLSL prelude. Layouts must stay in sync.
///
/// SIMD4 fields keep the struct trivially std140/MSL-compatible (16-byte
/// aligned, no padding surprises).
public struct SDUniforms {
    /// xy: this display's drawable size in pixels; z: content scale;
    /// w: canvas pixels per drawable pixel (1 except mixed-DPI spans).
    public var resolution: SIMD4<Float>
    /// xy: virtual canvas size in pixels; zw: this display's top-left origin in the canvas.
    public var canvas: SIMD4<Float>
    /// x: time (s, shared clock); y: time delta; z: frame rate; w: frame index.
    public var time: SIMD4<Float>
    /// ShaderToy iMouse semantics, in canvas pixels, bottom-left origin.
    public var mouse: SIMD4<Float>
    /// x: year; y: month; z: day; w: seconds since midnight.
    public var date: SIMD4<Float>
    /// x: display index; y: display count; z: multi-display mode raw value; w: unused.
    public var display: SIMD4<Float>
    /// iChannel0..3 texture resolutions (xy) — zero when unbound.
    public var channelResolution: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)

    public init(viewport: ViewportInfo, time: Float, timeDelta: Float, frameRate: Float, frameIndex: UInt64) {
        resolution = SIMD4(viewport.drawableSize.x, viewport.drawableSize.y,
                           viewport.scale, viewport.canvasScaleRatio)
        canvas = SIMD4(viewport.canvasSize.x, viewport.canvasSize.y,
                       viewport.originInCanvas.x, viewport.originInCanvas.y)
        self.time = SIMD4(time, timeDelta, frameRate, Float(frameIndex % (1 << 24)))
        mouse = .zero

        let now = Date()
        let cal = Calendar.current
        let c = cal.dateComponents([.year, .month, .day], from: now)
        let midnight = cal.startOfDay(for: now)
        date = SIMD4(Float(c.year ?? 0), Float(c.month ?? 0), Float(c.day ?? 0),
                     Float(now.timeIntervalSince(midnight)))

        display = SIMD4(Float(viewport.displayIndex), Float(viewport.displayCount),
                        Float(viewport.mode.rawValue), 0)
        channelResolution = (.zero, .zero, .zero, .zero)
    }
}
