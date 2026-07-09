import Foundation

/// Built-in wallpaper shader gallery. Every shader is canvas-space (seamless
/// across displays in spanned mode), declares `// @param` sliders, and is
/// tuned to stay cheap at 60 fps fullscreen. Sources compile against the
/// shared MSL header (`BuiltinShaders.mslHeader`), including its noise helpers.
public enum ShaderGallery {

    /// Domain-warped fractal clouds with sparse twinkling stars.
    public static let nebula = """
    // @param speed 0.0 2.0 0.35
    // @param hue 0.0 1.0 0.0
    // @param density 0.5 3.0 1.4

    fragment float4 sd_fragment_main(SDVertexOut in [[stage_in]],
                                     constant SDUniforms& u [[buffer(0)]]) {
        float2 c = sd_canvas_coord(in.position, u);
        float2 p = (c - 0.5 * u.canvas.xy) / u.canvas.y;
        float t = u.time.x * speed;

        // Domain-warped fbm: q warps the lookup of f for billowing clouds.
        float2 q = float2(sd_fbm(p * density + t * 0.15),
                          sd_fbm(p * density + float2(5.2, 1.3) - t * 0.12));
        float f = sd_fbm(p * density + q * 1.6 + t * 0.05);

        // Explicit violet → magenta → cyan stops (cos-palettes desaturate here).
        // Clouds are ADDED over the deep base — attenuating twice goes black.
        float fr = smoothstep(0.2, 0.66, f);
        float3 deep = float3(0.035, 0.02, 0.09);
        float3 violet = float3(0.22, 0.10, 0.45);
        float3 magenta = float3(0.80, 0.28, 0.78);
        float3 cyan = float3(0.45, 0.80, 1.0);
        float3 col = deep + mix(violet * 1.4, magenta, fr) * fr * (0.7 + 0.5 * fr);
        // Bright filaments where the warp field folds over itself.
        col += cyan * 0.5 * pow(fr, 3.0) * (0.4 + q.x);
        col = col / (1.0 + col * 0.25);          // soft shoulder, no clipped pinks
        // The hue slider rotates color channels for teal/gold variants.
        col = mix(col, col.brg, hue);

        // Sparse stars: one candidate per 24px cell, few survive the hash cut.
        float2 cell = floor(c / 24.0);
        float h = sd_hash21(cell);
        float2 off = 0.2 + 0.6 * sd_hash22(cell);
        float dstar = length(fract(c / 24.0) - off);
        float twinkle = 0.6 + 0.4 * sin(t * 3.0 + h * 40.0);
        col += smoothstep(0.995, 1.0, h) * twinkle * smoothstep(0.16, 0.0, dstar);

        col = col / (1.0 + col * 0.35);
        return float4(col, 1.0);
    }
    """

    /// Pearlescent fabric: noise-warped bands with a moving sheen.
    public static let silk = """
    // @param speed 0.0 2.0 0.5
    // @param hue 0.0 1.0 0.78
    // @param folds 1.0 8.0 3.0

    fragment float4 sd_fragment_main(SDVertexOut in [[stage_in]],
                                     constant SDUniforms& u [[buffer(0)]]) {
        float2 c = sd_canvas_coord(in.position, u);
        float2 p = (c - 0.5 * u.canvas.xy) / u.canvas.y;
        float t = u.time.x * speed;

        // Gentle warp so the folds undulate without dissolving into fog.
        float w = sd_fbm(p * 1.6 + float2(0.0, t * 0.12));
        float band = sin((p.y * folds + w * 1.1 + p.x * 0.6) * 3.14159 + t * 0.6);
        float v = 0.5 + 0.5 * band;
        // Second finer fold set for fabric structure.
        float v2 = 0.5 + 0.5 * sin((p.y * folds * 3.0 + w * 1.8 - p.x * 0.9) * 3.14159 - t * 0.4);

        // One saturated base hue, shaded by the folds — reads as dyed satin.
        float3 base = 0.5 + 0.5 * cos(6.2831853 * (hue + float3(0.0, 0.07, 0.15)));
        float3 col = base * (0.18 + 0.75 * smoothstep(0.05, 0.95, v));
        col += base * 0.20 * v2 * v;                                  // fine weave shimmer
        col += float3(0.9, 0.95, 1.0) * pow(v, 14.0) * pow(v2, 2.0) * 0.45;  // specular sheen
        return float4(col, 1.0);
    }
    """

    /// Slow metaball blobs in a warm lamp palette.
    public static let lavaLamp = """
    // @param speed 0.0 2.0 0.5
    // @param warmth 0.0 1.0 0.02
    // @param blobSize 0.4 2.0 1.0

    fragment float4 sd_fragment_main(SDVertexOut in [[stage_in]],
                                     constant SDUniforms& u [[buffer(0)]]) {
        float2 c = sd_canvas_coord(in.position, u);
        float2 p = (c - 0.5 * u.canvas.xy) / u.canvas.y;
        float t = u.time.x * speed;

        float f = 0.0;
        for (int i = 0; i < 6; i++) {
            float fi = float(i);
            float2 bp = float2(sin(t * (0.31 + 0.11 * fi) + fi * 2.399) * 0.55,
                               cos(t * (0.23 + 0.07 * fi) + fi * 1.618) * 0.38);
            float2 d = p - bp;
            f += 0.011 * blobSize / (0.004 + dot(d, d));
        }

        float3 bg = mix(float3(0.09, 0.015, 0.03), float3(0.03, 0.02, 0.09), warmth)
                  * (1.0 - length(p) * 0.35);
        float3 blob = 0.5 + 0.5 * cos(6.2831853 * (warmth + float3(0.0, 0.07, 0.16)));
        float3 core = mix(blob, float3(1.0, 0.95, 0.8), 0.6);
        float3 col = mix(bg, blob, smoothstep(0.85, 1.15, f));
        col = mix(col, core, smoothstep(1.9, 2.6, f));
        return float4(col, 1.0);
    }
    """

    /// Three-layer parallax starfield with twinkle.
    public static let starfield = """
    // @param speed 0.0 2.0 0.4
    // @param density 0.5 2.5 1.2
    // @param twinkle 0.0 1.0 0.6

    fragment float4 sd_fragment_main(SDVertexOut in [[stage_in]],
                                     constant SDUniforms& u [[buffer(0)]]) {
        float2 c = sd_canvas_coord(in.position, u);
        float t = u.time.x;
        float2 pn = c / u.canvas.xy;

        float3 col = mix(float3(0.008, 0.010, 0.028), float3(0.030, 0.018, 0.055), pn.y);

        for (int layer = 0; layer < 3; layer++) {
            float fl = float(layer);
            float cellPx = 150.0 / (density * (1.0 + fl * 0.8));
            // Nearer layers drift faster (parallax).
            float2 gp = (c + float2(t * speed * (8.0 + 20.0 * fl), 0.0)) / cellPx;
            float2 cell = floor(gp);
            float2 f = fract(gp);
            float h = sd_hash21(cell + fl * 77.7);
            float exists = step(0.72, h);
            float bright = (h - 0.72) / 0.28;
            float2 pos = 0.15 + 0.7 * sd_hash22(cell + fl * 31.3);
            float d = length(f - pos);
            float tw = 1.0 - twinkle * 0.5 * (1.0 + sin(t * (2.0 + 4.0 * h) + h * 50.0));
            float3 tint = mix(float3(0.75, 0.85, 1.0), float3(1.0, 0.9, 0.75),
                              sd_hash21(cell + 9.1));
            float radius = 0.04 + 0.10 * bright + 0.05 * fl;
            col += exists * (0.25 + 0.75 * bright) * tw
                 * smoothstep(radius, 0.0, d) * tint * (0.5 + 0.25 * fl);
        }
        return float4(min(col, 1.0), 1.0);
    }
    """

    /// Saturated demoscene plasma.
    public static let retroPlasma = """
    // @param speed 0.0 3.0 0.8
    // @param scale 1.0 12.0 5.0
    // @param pastel 0.0 1.0 0.25

    fragment float4 sd_fragment_main(SDVertexOut in [[stage_in]],
                                     constant SDUniforms& u [[buffer(0)]]) {
        float2 c = sd_canvas_coord(in.position, u);
        float2 p = (c - 0.5 * u.canvas.xy) / u.canvas.y * scale;
        float t = u.time.x * speed;

        float v = sin(p.x + t)
                + sin(p.y + t * 1.3)
                + sin((p.x + p.y) * 0.7 + t * 0.7)
                + sin(length(p) * 1.1 + t * 1.7);
        float3 col = 0.5 + 0.5 * cos(v * 1.2 + float3(0.0, 2.094, 4.188) + t * 0.2);
        col = mix(col, float3(0.85), pastel);
        return float4(col, 1.0);
    }
    """

    /// Animated Voronoi cells with glowing borders — stained glass.
    public static let stainedGlass = """
    // @param speed 0.0 2.0 0.5
    // @param cells 2.0 16.0 6.0
    // @param hue 0.0 1.0 0.55

    fragment float4 sd_fragment_main(SDVertexOut in [[stage_in]],
                                     constant SDUniforms& u [[buffer(0)]]) {
        float2 c = sd_canvas_coord(in.position, u);
        float2 p = (c - 0.5 * u.canvas.xy) / u.canvas.y;
        float t = u.time.x * speed;

        float2 gp = p * cells + 50.0;
        float2 id = floor(gp);
        float2 f = fract(gp);

        float F1 = 8.0, F2 = 8.0;
        float2 bestID = id;
        for (int y = -1; y <= 1; y++) {
            for (int x = -1; x <= 1; x++) {
                float2 nb = float2(float(x), float(y));
                float2 rp = 0.5 + 0.35 * sin(t * 0.6 + 6.2831853 * sd_hash22(id + nb));
                float2 diff = nb + rp - f;
                float d = dot(diff, diff);
                if (d < F1) { F2 = F1; F1 = d; bestID = id + nb; }
                else if (d < F2) { F2 = d; }
            }
        }
        float edge = sqrt(F2) - sqrt(F1);

        float3 col = 0.5 + 0.5 * cos(6.2831853 * (hue + sd_hash21(bestID) * 0.28
                                                  + float3(0.0, 0.1, 0.22)));
        col *= 0.5 + 0.5 * smoothstep(0.0, 0.9, 1.0 - sqrt(F1));   // inner shading
        col = mix(col, float3(0.95, 0.98, 1.0), smoothstep(0.07, 0.0, edge)); // leading
        return float4(col, 1.0);
    }
    """

    /// Layered mountain silhouettes at dusk (atmospheric perspective).
    public static let duskRidges = """
    // @param speed 0.0 2.0 0.6
    // @param haze 0.0 1.0 0.5
    // @param glow 0.0 1.0 0.6

    fragment float4 sd_fragment_main(SDVertexOut in [[stage_in]],
                                     constant SDUniforms& u [[buffer(0)]]) {
        float2 c = sd_canvas_coord(in.position, u);
        float2 pn = c / u.canvas.xy;          // 0..1, y down
        float t = u.time.x * speed;

        // Dusk sky: indigo overhead into an amber horizon band, with slow
        // drifting cloud haze so the scene visibly lives.
        float aspect = u.canvas.x / u.canvas.y;
        float3 sky = mix(float3(0.10, 0.07, 0.22), float3(0.95, 0.55, 0.25) * (0.4 + 0.6 * glow),
                         pow(pn.y, 1.8));
        float clouds = sd_fbm(float2(pn.x * 3.0 * aspect + t * 0.08, pn.y * 5.0 - t * 0.015));
        sky += float3(0.9, 0.5, 0.4) * clouds * clouds * 0.18 * (1.0 - pn.y) * glow;
        float3 col = sky;

        for (int i = 0; i < 5; i++) {
            float fi = float(i);
            float base = 0.46 + fi * 0.115;
            float amp = 0.05 + 0.025 * fi;
            float ridge = base + amp * (sd_fbm(float2(pn.x * (2.0 + 0.9 * fi) * aspect
                                                      + fi * 7.3 + t * 0.03 * (fi + 1.0),
                                                      fi * 3.1)) - 0.5) * 2.0;
            float mask = smoothstep(ridge - 0.0015, ridge + 0.0015, pn.y);
            float3 sil = mix(float3(0.88, 0.45, 0.30), float3(0.04, 0.02, 0.09),
                             (fi + 1.0) / 5.0 * (0.55 + 0.45 * (1.0 - haze)));
            col = mix(col, sil, mask);
        }
        return float4(col, 1.0);
    }
    """

    /// Falling neon streaks in parallax columns.
    public static let neonRain = """
    // @param speed 0.0 2.0 0.6
    // @param hue 0.0 1.0 0.42
    // @param columns 20.0 120.0 60.0

    fragment float4 sd_fragment_main(SDVertexOut in [[stage_in]],
                                     constant SDUniforms& u [[buffer(0)]]) {
        float2 c = sd_canvas_coord(in.position, u);
        float t = u.time.x * speed;
        float3 col = float3(0.008, 0.012, 0.02) * (1.0 + c.y / u.canvas.y);

        for (int layer = 0; layer < 2; layer++) {
            float fl = float(layer);
            float colW = u.canvas.x / (columns * (1.0 - 0.35 * fl));
            float xcell = floor(c.x / colW + fl * 913.0);
            float h = sd_hash21(float2(xcell, 3.7 + fl));
            float fall = 0.25 + 0.85 * h;
            float d = fract(c.y / u.canvas.y - t * fall - h * 9.0);
            float xq = fract(c.x / colW);
            float across = smoothstep(0.5, 0.18, abs(xq - 0.5));
            float tail = pow(1.0 - d, 6.0);
            float head = pow(1.0 - d, 60.0) * 1.6;
            float3 neon = 0.5 + 0.5 * cos(6.2831853 * (hue + h * 0.07 + float3(0.0, 0.15, 0.3)));
            col += (tail * 0.35 + head) * across * neon * (0.55 + 0.45 * fl) * (0.3 + 0.7 * h);
        }
        return float4(col / (1.0 + col * 0.3), 1.0);
    }
    """

    /// Smooth mesh gradient from orbiting color sources.
    public static let meshFlow = """
    // @param speed 0.0 2.0 0.4
    // @param hue 0.0 1.0 0.6
    // @param contrast 0.5 3.0 1.3

    fragment float4 sd_fragment_main(SDVertexOut in [[stage_in]],
                                     constant SDUniforms& u [[buffer(0)]]) {
        float2 c = sd_canvas_coord(in.position, u);
        float2 p = c / u.canvas.xy;
        p.x *= u.canvas.x / u.canvas.y;
        float t = u.time.x * speed;
        float aspect = u.canvas.x / u.canvas.y;

        float3 acc = float3(0.0);
        float wsum = 0.0;
        for (int i = 0; i < 6; i++) {
            float fi = float(i);
            float2 sp = float2(0.5 * aspect + 0.42 * aspect * sin(t * (0.21 + 0.05 * fi) + fi * 2.4),
                               0.5 + 0.40 * cos(t * (0.17 + 0.06 * fi) + fi * 1.7));
            float3 sc = 0.55 + 0.45 * cos(6.2831853 * (hue + fi * 0.13 + float3(0.0, 0.11, 0.23)));
            float2 d = p - sp;
            float w = 1.0 / pow(0.015 + dot(d, d), contrast);
            acc += sc * w;
            wsum += w;
        }
        float3 col = acc / wsum;
        col = pow(col, float3(1.1));
        return float4(col, 1.0);
    }
    """

    /// Drifting soft-focus bokeh discs over a warm night blur.
    public static let bokeh = """
    // @param speed 0.0 2.0 0.4
    // @param hue 0.0 1.0 0.07
    // @param amount 0.3 1.0 0.65

    fragment float4 sd_fragment_main(SDVertexOut in [[stage_in]],
                                     constant SDUniforms& u [[buffer(0)]]) {
        float2 c = sd_canvas_coord(in.position, u);
        float t = u.time.x * speed;
        float2 pn = c / u.canvas.xy;

        float3 col = mix(float3(0.05, 0.028, 0.02), float3(0.11, 0.05, 0.035), 1.0 - pn.y)
                   * (0.8 + 0.2 * sd_fbm(pn * 3.0));

        for (int layer = 0; layer < 3; layer++) {
            float fl = float(layer);
            float cellPx = 300.0 - 85.0 * fl;
            float2 gp = (c + float2(t * (6.0 + 9.0 * fl), sin(t * 0.35 + fl) * 6.0)) / cellPx;
            float2 cell = floor(gp);
            float2 f = fract(gp);
            float h = sd_hash21(cell + fl * 13.1);
            float exists = step(1.0 - amount * 0.6, h);
            // Keep pos+radius inside the cell so discs never clip at cell edges.
            float2 pos = 0.34 + 0.32 * sd_hash22(cell + fl * 5.7);
            float r = 0.10 + 0.20 * fract(h * 7.31);
            float d = length(f - pos);
            // Soft disc with a slightly brighter rim = out-of-focus highlight.
            float disc = smoothstep(r, r - 0.025, d);
            float rim = smoothstep(r * 0.7, r * 0.97, d);
            float3 tint = 0.5 + 0.5 * cos(6.2831853 * (hue + fract(h * 3.7) * 0.18
                                                       + float3(0.0, 0.09, 0.20)));
            col += exists * disc * (0.45 + 0.55 * rim) * tint * (0.30 + 0.18 * fl);
        }
        return float4(col / (1.0 + col * 0.25), 1.0);
    }
    """
}

public extension BuiltinShaders {
    /// Registry: `builtin:` item source → MSL fragment source.
    static func source(forBuiltin itemSource: String) -> String? {
        switch itemSource {
        case "builtin:aurora": defaultFragment
        case "builtin:span-diagnostic": spanDiagnosticFragment
        case "builtin:gradient-grid": gradientGridFragment
        case "builtin:nebula": ShaderGallery.nebula
        case "builtin:silk": ShaderGallery.silk
        case "builtin:lava-lamp": ShaderGallery.lavaLamp
        case "builtin:starfield": ShaderGallery.starfield
        case "builtin:retro-plasma": ShaderGallery.retroPlasma
        case "builtin:stained-glass": ShaderGallery.stainedGlass
        case "builtin:dusk-ridges": ShaderGallery.duskRidges
        case "builtin:neon-rain": ShaderGallery.neonRain
        case "builtin:mesh-flow": ShaderGallery.meshFlow
        case "builtin:bokeh": ShaderGallery.bokeh
        case "builtin:spectrum-ribbon": ShaderGallery.spectrumRibbon
        case "builtin:liquid-chrome": ShaderGallery.liquidChrome
        case "builtin:soft-orb": ShaderGallery.softOrb
        case "builtin:glass-aurora": ShaderGallery.glassAurora
        case "builtin:prism-flow": ShaderGallery.prismFlow
        case "builtin:frosted-bloom": ShaderGallery.frostedBloom
        case "builtin:deep-spectrum": ShaderGallery.deepSpectrum
        case "builtin:satin-wave": ShaderGallery.satinWave
        case "builtin:halo-glow": ShaderGallery.haloGlow
        case "builtin:vapor-peaks": ShaderGallery.vaporPeaks
        default: nil
        }
    }
}
