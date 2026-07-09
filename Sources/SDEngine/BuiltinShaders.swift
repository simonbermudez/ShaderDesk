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

    // --- Noise helpers, available to every Metal shader ---

    static inline float sd_hash21(float2 p) {
        p = fract(p * float2(123.34, 456.21));
        p += dot(p, p + 45.32);
        return fract(p.x * p.y);
    }

    static inline float2 sd_hash22(float2 p) {
        float n = sin(dot(p, float2(41.0, 289.0)));
        return fract(float2(262144.0, 32768.0) * n);
    }

    // Value noise in [0, 1].
    static inline float sd_noise(float2 p) {
        float2 i = floor(p), f = fract(p);
        float2 e = f * f * (3.0 - 2.0 * f);
        float a = sd_hash21(i);
        float b = sd_hash21(i + float2(1.0, 0.0));
        float c = sd_hash21(i + float2(0.0, 1.0));
        float d = sd_hash21(i + float2(1.0, 1.0));
        return mix(mix(a, b, e.x), mix(c, d, e.x), e.y);
    }

    // 4-octave fractal noise in roughly [0, 1].
    static inline float sd_fbm(float2 p) {
        float v = 0.0, a = 0.5;
        for (int i = 0; i < 4; i++) {
            v += a * sd_noise(p);
            p = p * 2.03 + float2(17.3, 9.1);
            a *= 0.5;
        }
        return v;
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

    /// Gradient Grid: rounded tiles sampling a slowly flowing pastel gradient
    /// field (in the style of shaders.com's gradient-grid effects; original
    /// implementation). Canvas-space, so tiles run seamlessly across displays.
    /// The @param pragmas surface as sliders when duplicated into the editor.
    public static let gradientGridFragment = """
    // @param speed 0.0 3.0 0.8
    // @param density 4.0 32.0 12.0
    // @param gap 0.02 0.4 0.14
    // @param rounding 0.0 1.0 0.55
    // @param hue 0.0 1.0 0.62

    static inline float sd_gg_hash(float2 p) {
        return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453);
    }

    static inline float sd_gg_rounded_box(float2 p, float2 b, float r) {
        float2 q = abs(p) - b + r;
        return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
    }

    fragment float4 sd_fragment_main(SDVertexOut in [[stage_in]],
                                     constant SDUniforms& u [[buffer(0)]]) {
        float2 c = sd_canvas_coord(in.position, u);
        float t = u.time.x * speed;

        // Square tiles sized against canvas height; grid-local coordinates.
        float cell = u.canvas.y / density;
        float2 gv = c / cell;
        float2 id = floor(gv);
        float2 f = fract(gv) - 0.5;

        // Flowing gradient field, sampled at the tile center so each tile is a
        // flat swatch of a larger drifting mesh gradient.
        float2 pc = (id + 0.5) * cell / u.canvas.y;
        float w = sin(pc.x * 1.9 + t * 0.60)
                + sin(pc.y * 1.5 - t * 0.45 + sin(pc.x * 1.1 + t * 0.30))
                + sin((pc.x + pc.y) * 1.3 + t * 0.75);
        w *= 0.1666;

        // Analogous pastel palette drifting around the base hue.
        float3 col = 0.5 + 0.5 * cos(6.2831853 * (hue + w * 0.35 + float3(0.00, 0.09, 0.18)));
        col = mix(col, float3(0.92), 0.25);
        // Per-tile shimmer, phase-offset by a hash so tiles never pulse in sync.
        col *= 0.94 + 0.06 * sin(t * 1.3 + sd_gg_hash(id) * 6.2831853);
        // Soft top-lit shading within each tile.
        col *= 1.0 - (f.y + 0.5) * 0.10;

        // Rounded-tile mask with derivative-based anti-aliasing.
        float halfSize = 0.5 - gap * 0.5;
        float r = rounding * halfSize * 0.9;
        float d = sd_gg_rounded_box(f, float2(halfSize, halfSize), r);
        float aa = fwidth(d) + 1e-4;
        float mask = smoothstep(aa, -aa, d);

        float3 bg = col * 0.16 + float3(0.02, 0.02, 0.035);
        return float4(mix(bg, col, mask), 1.0);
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
