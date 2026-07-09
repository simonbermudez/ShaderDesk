import Foundation

/// Second built-in gallery batch, styled after Apple's own visual design
/// language: soft glowing orbs, spectrum ribbons, liquid metal, frosted glass
/// vibrancy, prism light, bloom, and misty dynamic-wallpaper ridges. Same
/// contract as `ShaderGallery`: canvas-space, `// @param` sliders, cheap at
/// 60 fps fullscreen.
public extension ShaderGallery {

    /// WWDC/keynote-style flowing color ribbons on black.
    static let spectrumRibbon = """
    // @param speed 0.0 2.0 0.5
    // @param count 2.0 6.0 4.0
    // @param glow 0.2 2.0 1.0

    fragment float4 sd_fragment_main(SDVertexOut in [[stage_in]],
                                     constant SDUniforms& u [[buffer(0)]]) {
        float2 c = sd_canvas_coord(in.position, u);
        float2 p = c / u.canvas.xy;
        float aspect = u.canvas.x / u.canvas.y;
        float t = u.time.x * speed;

        float3 col = float3(0.010, 0.010, 0.016);
        int n = int(count);
        for (int i = 0; i < 6; i++) {
            if (i >= n) break;
            float fi = float(i);
            float warp = sd_fbm(float2(p.x * 2.0 * aspect + t * 0.2 + fi * 3.1, fi * 5.0)) - 0.5;
            float ribbonY = 0.5 + 0.35 * sin(p.x * 3.0 * aspect + t * (0.4 + fi * 0.15) + fi * 2.0)
                           + warp * 0.30;
            float d = abs(p.y - ribbonY);
            float3 ribbonColor = 0.5 + 0.5 * cos(6.2831853 * (fi / count + t * 0.05
                                                              + float3(0.0, 0.13, 0.29)));
            float band = glow * 0.0055 / (d * d + 0.0014);
            col += ribbonColor * band * (0.30 + 0.9 / count);
        }
        col = col / (1.0 + col * 0.9);   // stronger compression: keep ribbons colored, not white
        return float4(col, 1.0);
    }
    """

    /// Brushed liquid-metal flow with a warm/cool tint and moving specular streaks.
    static let liquidChrome = """
    // @param speed 0.0 2.0 0.4
    // @param tint 0.0 1.0 0.55
    // @param sheen 0.0 1.0 0.6

    fragment float4 sd_fragment_main(SDVertexOut in [[stage_in]],
                                     constant SDUniforms& u [[buffer(0)]]) {
        float2 c = sd_canvas_coord(in.position, u);
        float2 p = (c - 0.5 * u.canvas.xy) / u.canvas.y;
        float t = u.time.x * speed;

        // Large, slow warp so the metal reads as smooth flowing liquid, not
        // a jagged topo map — small-scale fbm at high pow() aliases badly.
        float2 warp = float2(sd_fbm(p * 0.55 + t * 0.10), sd_fbm(p * 0.55 - t * 0.08 + 8.0));
        float flow = sd_fbm(p * 0.7 + warp * 0.8 + t * 0.04);

        float lum = 0.30 + 0.55 * flow;
        float3 cool = float3(0.62, 0.74, 0.94);
        float3 warm = float3(0.97, 0.82, 0.60);
        float3 col = lum * mix(cool, warm, tint);

        // A soft gaussian specular band sweeping across, independent of the
        // noisy flow field, so it stays a clean highlight rather than moiré.
        float streakPos = fract(p.x * 0.12 + p.y * 0.04 + t * 0.06);
        float streak = exp(-pow((streakPos - 0.5) * 13.0, 2.0));
        col += streak * sheen * 0.55 * (0.6 + 0.4 * flow);

        return float4(col, 1.0);
    }
    """

    /// Soft glowing rainbow orb with an organic swirling core — an
    /// Apple-Intelligence-style ambient glow.
    static let softOrb = """
    // @param speed 0.0 2.0 0.5
    // @param hue 0.0 1.0 0.55
    // @param size 0.2 0.7 0.42

    fragment float4 sd_fragment_main(SDVertexOut in [[stage_in]],
                                     constant SDUniforms& u [[buffer(0)]]) {
        float2 c = sd_canvas_coord(in.position, u);
        float2 p = (c - 0.5 * u.canvas.xy) / u.canvas.y;
        float t = u.time.x * speed;

        float r = length(p);
        float radius = size * (1.0 + 0.06 * sin(t * 0.8));
        // Rotate p by an angle that varies smoothly with r and t — this reads
        // as a swirl but, unlike atan2(y,x), has no branch-cut discontinuity.
        float rot = t * 0.6 - r * 2.4;
        float2 sp = float2(p.x * cos(rot) - p.y * sin(rot), p.x * sin(rot) + p.y * cos(rot));
        float warp = sd_fbm(p * 3.0 + t * 0.3) - 0.5;
        float swirl = sp.x * 2.2 + r * 1.5 + warp * 2.2;

        float3 spectrum = 0.5 + 0.5 * cos(6.2831853 * (hue + swirl * 0.15 + float3(0.0, 0.12, 0.28)));
        float glow = smoothstep(radius * 1.7, 0.0, r);
        float core = smoothstep(radius, radius * 0.28, r);

        float3 bg = float3(0.010, 0.010, 0.020);
        float3 col = mix(bg, spectrum * 0.65, glow * 0.75);
        col = mix(col, spectrum * 1.25, core);
        return float4(col, 1.0);
    }
    """

    /// Blurred pastel color blobs behind a subtle frosted-glass grain — a
    /// Control-Center-style vibrancy material.
    static let glassAurora = """
    // @param speed 0.0 2.0 0.3
    // @param hue 0.0 1.0 0.6
    // @param frost 0.0 1.0 0.35

    fragment float4 sd_fragment_main(SDVertexOut in [[stage_in]],
                                     constant SDUniforms& u [[buffer(0)]]) {
        float2 c = sd_canvas_coord(in.position, u);
        float2 p = c / u.canvas.xy;
        float aspect = u.canvas.x / u.canvas.y;
        float t = u.time.x * speed;

        float3 col = float3(0.0);
        float wsum = 0.0;
        for (int i = 0; i < 5; i++) {
            float fi = float(i);
            float2 sp = float2(0.5 * aspect + 0.40 * aspect * sin(t * (0.20 + 0.04 * fi) + fi * 2.1),
                               0.5 + 0.38 * cos(t * (0.15 + 0.05 * fi) + fi * 1.5));
            float3 sc = 0.55 + 0.45 * cos(6.2831853 * (hue + fi * 0.17 + float3(0.0, 0.13, 0.27)));
            float2 pp = p; pp.x *= aspect;
            float d = length(pp - sp);
            // pow() sharpens the falloff so blobs stay distinct color regions
            // instead of averaging into a flat gray smear.
            float w = 1.0 / pow(0.05 + d * d * 2.2, 1.35);
            col += sc * w;
            wsum += w;
        }
        col /= max(wsum, 0.001);
        col *= 1.15;   // slight saturation/brightness lift

        float grain = sd_hash21(floor(c * 0.6)) - 0.5;
        col += grain * frost * 0.05;

        float vig = 1.0 - 0.25 * length(p - 0.5);
        col *= vig;
        return float4(col, 1.0);
    }
    """

    /// Iridescent chromatic bands sweeping through a warped diagonal axis —
    /// light through a prism.
    static let prismFlow = """
    // @param speed 0.0 2.0 0.4
    // @param bands 4.0 24.0 10.0
    // @param spread 0.0 1.0 0.4

    fragment float4 sd_fragment_main(SDVertexOut in [[stage_in]],
                                     constant SDUniforms& u [[buffer(0)]]) {
        float2 c = sd_canvas_coord(in.position, u);
        float2 p = (c - 0.5 * u.canvas.xy) / u.canvas.y;
        float t = u.time.x * speed;

        float axis = (p.x + p.y * 0.6) * bands + sd_fbm(p * 1.2 + t * 0.1) * 3.0;
        float r = 0.5 + 0.5 * sin(axis + t + spread * 2.0);
        float g = 0.5 + 0.5 * sin(axis + t);
        float b = 0.5 + 0.5 * sin(axis + t - spread * 2.0);

        float3 col = pow(float3(r, g, b), float3(1.4));
        col *= 1.0 - 0.3 * length(p);
        return float4(col, 1.0);
    }
    """

    /// Soft overlapping pastel bloom circles on a near-white field — a
    /// Fitness-style gentle background.
    static let frostedBloom = """
    // @param speed 0.0 2.0 0.35
    // @param hue 0.0 1.0 0.5
    // @param bloom 0.3 1.5 0.9

    fragment float4 sd_fragment_main(SDVertexOut in [[stage_in]],
                                     constant SDUniforms& u [[buffer(0)]]) {
        float2 c = sd_canvas_coord(in.position, u);
        float2 p = c / u.canvas.xy;
        float aspect = u.canvas.x / u.canvas.y;
        float t = u.time.x * speed;

        float3 col = float3(0.97, 0.965, 0.98);
        for (int i = 0; i < 5; i++) {
            float fi = float(i);
            float2 sp = float2(0.5 * aspect + 0.38 * aspect * sin(t * (0.18 + 0.03 * fi) + fi * 1.9),
                               0.5 + 0.34 * cos(t * (0.14 + 0.04 * fi) + fi * 2.6));
            float2 pp = p; pp.x *= aspect;
            float d = length(pp - sp);
            float3 sc = 0.6 + 0.4 * cos(6.2831853 * (hue + fi * 0.09 + float3(0.0, 0.08, 0.18)));
            float glow = saturate(bloom * 0.05 / (d * d + 0.01));
            col = mix(col, sc, glow);
        }
        return float4(min(col, float3(1.0)), 1.0);
    }
    """

    /// A single vivid spectrum band sweeping across a near-black field.
    static let deepSpectrum = """
    // @param speed 0.0 2.0 0.3
    // @param width 0.1 0.8 0.35
    // @param angle -1.0 1.0 0.3

    fragment float4 sd_fragment_main(SDVertexOut in [[stage_in]],
                                     constant SDUniforms& u [[buffer(0)]]) {
        float2 c = sd_canvas_coord(in.position, u);
        float aspect = u.canvas.x / u.canvas.y;
        float2 p = c / u.canvas.xy - 0.5;
        p.x *= aspect;
        float t = u.time.x * speed;

        float axis = p.x * cos(angle) + p.y * sin(angle);
        float sweep = fract(axis * 0.6 + t * 0.15 + 0.5);
        float d = abs(sweep - 0.5);
        float mask = smoothstep(width, width * 0.2, d);

        float3 spectrum = 0.5 + 0.5 * cos(6.2831853 * (sweep + float3(0.0, 0.33, 0.67)));
        float3 bg = float3(0.02, 0.02, 0.035);
        float3 col = mix(bg, spectrum, mask);
        col += spectrum * 0.15 * mask * mask;
        return float4(col, 1.0);
    }
    """

    /// Smooth pastel satin ribbon field, warped organically — the flowing
    /// solid-color-region look of an iOS abstract lock-screen wallpaper.
    static let satinWave = """
    // @param speed 0.0 2.0 0.4
    // @param hue 0.0 1.0 0.5
    // @param waves 1.0 5.0 2.0

    fragment float4 sd_fragment_main(SDVertexOut in [[stage_in]],
                                     constant SDUniforms& u [[buffer(0)]]) {
        float2 c = sd_canvas_coord(in.position, u);
        float2 p = c / u.canvas.xy;
        float aspect = u.canvas.x / u.canvas.y;
        float t = u.time.x * speed;

        float warp = sd_fbm(float2(p.x * aspect * waves, p.y * 3.0) + t * 0.08);
        float field = p.y + 0.25 * sin(p.x * aspect * waves * 1.3 + t * 0.5) + warp * 0.35;

        float3 col = 0.55 + 0.45 * cos(6.2831853 * (hue + field * 0.9 + float3(0.0, 0.11, 0.24)));
        col = mix(col, float3(1.0), 0.12);
        return float4(col, 1.0);
    }
    """

    /// Concentric pulsing rings emanating from center — a watch-face-style
    /// breathing halo.
    static let haloGlow = """
    // @param speed 0.0 2.0 0.6
    // @param hue 0.0 1.0 0.5
    // @param rings 3.0 12.0 6.0

    fragment float4 sd_fragment_main(SDVertexOut in [[stage_in]],
                                     constant SDUniforms& u [[buffer(0)]]) {
        float2 c = sd_canvas_coord(in.position, u);
        float2 p = (c - 0.5 * u.canvas.xy) / u.canvas.y;
        float t = u.time.x * speed;
        float r = length(p);

        float wave = 0.5 + 0.5 * sin(r * rings * 3.0 - t * 2.0);
        float falloff = exp(-r * 1.4);
        float3 ringColor = 0.5 + 0.5 * cos(6.2831853 * (hue + r * 0.3 - t * 0.05
                                                        + float3(0.0, 0.12, 0.26)));
        float3 col = float3(0.010, 0.010, 0.020) + ringColor * wave * falloff * 1.4;
        return float4(col, 1.0);
    }
    """

    /// Misty, soft-edged ridge silhouettes with a slow dawn-to-dusk color
    /// shift — a painterly take on macOS's own dynamic desktop wallpapers.
    static let vaporPeaks = """
    // @param speed 0.0 2.0 0.25
    // @param warmth 0.0 1.0 0.5
    // @param mist 0.0 1.0 0.5

    fragment float4 sd_fragment_main(SDVertexOut in [[stage_in]],
                                     constant SDUniforms& u [[buffer(0)]]) {
        float2 c = sd_canvas_coord(in.position, u);
        float2 pn = c / u.canvas.xy;
        float aspect = u.canvas.x / u.canvas.y;
        float t = u.time.x * speed;

        // Richer, more saturated stops (the previous mid-blend read as flat gray).
        float3 dawn = mix(float3(0.35, 0.55, 0.98), float3(0.99, 0.60, 0.32), warmth);
        float3 skyTop = mix(float3(0.05, 0.07, 0.24), float3(0.32, 0.10, 0.24), warmth);
        float3 sky = mix(skyTop, dawn, pow(pn.y, 1.6));

        float haze = sd_fbm(float2(pn.x * 2.0 * aspect + t * 0.12, pn.y * 4.0 - t * 0.03));
        sky += dawn * haze * 0.18 * mist;

        float3 col = sky;
        for (int i = 0; i < 4; i++) {
            float fi = float(i);
            float baseY = 0.42 + fi * 0.14;
            float ridge = baseY + 0.05 * (sd_fbm(float2(pn.x * (1.5 + 0.6 * fi) * aspect
                                                        + fi * 4.0 + t * 0.08 * (fi + 1.0), fi * 2.0)) - 0.5) * 2.0;
            float soft = mix(0.002, 0.06, mist);
            float mask = smoothstep(ridge - soft, ridge + soft, pn.y);
            float3 tone = mix(dawn * 0.55, float3(0.03, 0.02, 0.07), (fi + 1.0) / 4.0);
            col = mix(col, tone, mask);
        }
        return float4(col, 1.0);
    }
    """
}
