import Foundation

/// Runtime-compiled MSL sources. Everything ShaderDesk renders goes through
/// `MTLDevice.makeLibrary(source:)` — including built-ins — so the runtime
/// compile path is exercised from day one.
public enum BuiltinShaders {
    /// The shared MSL prelude: uniform struct (must match `SDUniforms` layout),
    /// fullscreen-triangle vertex shader, and coordinate helpers. User MSL
    /// fragments are appended after this header.
    public static let mslHeader = """
    #include <metal_stdlib>
    using namespace metal;

    struct SDUniforms {
        float4 resolution;   // xy: display drawable px; z: content scale; w: canvas px per drawable px
        float4 canvas;       // xy: canvas size px; zw: display origin in canvas (top-left)
        float4 time;         // x: time s; y: delta; z: fps; w: frame index
        float4 mouse;        // canvas px, bottom-left origin (ShaderToy semantics)
        float4 date;         // year, month, day, seconds since midnight
        float4 display;      // index, count, mode (0 clone / 1 independent / 2 span)
        float4 channelResolution[4];
    };

    struct SDVertexOut {
        float4 position [[position]];
    };

    vertex SDVertexOut sd_vertex_main(uint vid [[vertex_id]]) {
        // Fullscreen triangle: (-1,-1) (3,-1) (-1,3)
        float2 p = float2(float((vid << 1) & 2), float(vid & 2));
        SDVertexOut out;
        out.position = float4(p * 2.0 - 1.0, 0.0, 1.0);
        return out;
    }

    // Pixel position in canvas space, top-left origin. Use this to be seamless
    // across displays in spanned mode.
    static inline float2 sd_canvas_coord(float4 fragPosition, constant SDUniforms& u) {
        return fragPosition.xy * u.resolution.w + u.canvas.zw;
    }

    // ShaderToy-style fragCoord: canvas space, bottom-left origin.
    static inline float2 sd_shadertoy_coord(float4 fragPosition, constant SDUniforms& u) {
        float2 tl = sd_canvas_coord(fragPosition, u);
        return float2(tl.x, u.canvas.y - tl.y);
    }

    """

    /// Default wallpaper: slow aurora bands. Canvas-space, so it spans displays
    /// seamlessly and adapts to any resolution.
    public static let defaultFragment = """
    fragment float4 sd_fragment_main(SDVertexOut in [[stage_in]],
                                     constant SDUniforms& u [[buffer(0)]]) {
        float2 c = sd_canvas_coord(in.position, u);
        float2 p = (c - 0.5 * u.canvas.xy) / u.canvas.y;   // centered, aspect-correct
        float t = u.time.x * 0.25;

        float3 col = float3(0.015, 0.02, 0.05);            // night-sky base
        for (int i = 0; i < 5; i++) {
            float fi = float(i);
            float y = p.y
                    - 0.28 * sin(p.x * (1.6 + 0.6 * fi) + t * (1.0 + 0.3 * fi) + fi * 1.7)
                    - 0.12 * sin(p.x * 4.0 + t * 2.0 + fi)
                    + 0.30 - 0.15 * fi;
            float band = 0.004 / (0.002 + y * y * 4.0);
            float3 tint = 0.5 + 0.5 * cos(float3(0.0, 1.2, 2.4) + fi * 0.9 + t * 0.5);
            col += band * tint * 0.30;
        }
        col = col / (1.0 + col);                            // soft tone map
        col = pow(col, float3(0.4545));
        return float4(col, 1.0);
    }
    """

    /// Spanned-mode diagnostic: diagonal gradient plus a circle orbiting the
    /// canvas center. Any seam or time offset at a bezel is immediately visible.
    public static let spanDiagnosticFragment = """
    fragment float4 sd_fragment_main(SDVertexOut in [[stage_in]],
                                     constant SDUniforms& u [[buffer(0)]]) {
        float2 c = sd_canvas_coord(in.position, u);
        float2 uv = c / u.canvas.xy;
        float3 col = float3(uv.x, uv.y, 1.0 - uv.x);

        float2 center = 0.5 * u.canvas.xy
                      + 0.35 * min(u.canvas.x, u.canvas.y)
                      * float2(cos(u.time.x), sin(u.time.x));
        float d = length(c - center) - 0.06 * min(u.canvas.x, u.canvas.y);
        col = mix(float3(1.0), col, smoothstep(-2.0, 2.0, d));

        // Thin grid every 256 canvas px to check alignment.
        float2 g = fract(c / 256.0);
        if (min(g.x, g.y) < 0.008 || max(g.x, g.y) > 0.992) { col *= 0.6; }
        return float4(col, 1.0);
    }
    """
}
