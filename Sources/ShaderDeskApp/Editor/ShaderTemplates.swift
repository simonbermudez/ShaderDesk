import Foundation

/// Starter sources for new shaders. Both are canvas-aware, so they span
/// multiple displays seamlessly and adapt to any resolution.
enum ShaderTemplates {
    static let shadertoy = """
    // ShaderToy-style shader. fragCoord/iResolution are canvas-wide, so this
    // spans all displays seamlessly in Spanned mode.
    // @param speed 0.0 4.0 1.0
    // @param zoom 0.5 8.0 3.0

    void mainImage(out vec4 fragColor, in vec2 fragCoord) {
        vec2 uv = fragCoord / iResolution.xy;
        vec2 p = (fragCoord - 0.5 * iResolution.xy) / iResolution.y * zoom;

        float t = iTime * speed;
        float v = sin(p.x + t) + sin(p.y + t * 0.7)
                + sin(length(p) * 2.0 - t * 1.3);
        vec3 col = 0.5 + 0.5 * cos(v * 2.0 + vec3(0.0, 2.1, 4.2) + uv.xyx);

        fragColor = vec4(col, 1.0);
    }
    """

    static let msl = """
    // Native Metal fragment. SDUniforms gives you per-display resolution AND
    // the whole virtual canvas — use sd_canvas_coord for seamless spanning.
    // @param speed 0.0 4.0 1.0

    fragment float4 sd_fragment_main(SDVertexOut in [[stage_in]],
                                     constant SDUniforms& u [[buffer(0)]]) {
        float2 c = sd_canvas_coord(in.position, u);
        float2 p = (c - 0.5 * u.canvas.xy) / u.canvas.y;

        float t = u.time.x * speed;
        float3 col = 0.5 + 0.5 * cos(t + p.xyx * 4.0 + float3(0.0, 2.0, 4.0));
        return float4(col, 1.0);
    }
    """
}
