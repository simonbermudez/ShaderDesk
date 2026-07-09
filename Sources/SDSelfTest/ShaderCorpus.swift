// ShaderToy-dialect corpus: each shader exercises GLSL constructs that are
// structurally different in MSL (out/inout params, mutable globals, mod(),
// matrix constructors, arrays, structs). Every entry must translate and
// compile into a working Metal pipeline.

let shaderToyCorpus: [(name: String, glsl: String)] = [
    ("uv gradient + time", """
    void mainImage(out vec4 fragColor, in vec2 fragCoord) {
        vec2 uv = fragCoord / iResolution.xy;
        fragColor = vec4(uv, 0.5 + 0.5 * sin(iTime), 1.0);
    }
    """),

    ("mutable globals and helper with out param", """
    float g_scale = 2.0;
    void palette(in float t, out vec3 col) {
        col = 0.5 + 0.5 * cos(6.28318 * (t + vec3(0.0, 0.33, 0.67)));
    }
    void mainImage(out vec4 fragColor, in vec2 fragCoord) {
        g_scale += sin(iTime) * 0.5;
        vec3 col;
        palette(fragCoord.x / iResolution.x * g_scale, col);
        fragColor = vec4(col, 1.0);
    }
    """),

    ("mod, fract, loops, break", """
    void mainImage(out vec4 fragColor, in vec2 fragCoord) {
        vec2 p = mod(fragCoord, 64.0) / 64.0;
        float acc = 0.0;
        for (int i = 0; i < 8; i++) {
            acc += fract(p.x * float(i) + iTime * 0.1);
            if (acc > 3.0) break;
        }
        fragColor = vec4(vec3(acc / 4.0) * step(0.5, p.y), 1.0);
    }
    """),

    ("matrix constructors and multiplication", """
    void mainImage(out vec4 fragColor, in vec2 fragCoord) {
        vec2 uv = (fragCoord - 0.5 * iResolution.xy) / iResolution.y;
        float a = iTime * 0.3;
        mat2 rot = mat2(cos(a), -sin(a), sin(a), cos(a));
        uv = rot * uv;
        mat3 m = mat3(1.0);
        vec3 col = m * vec3(uv, 1.0);
        fragColor = vec4(abs(col), 1.0);
    }
    """),

    ("structs, arrays, inout param", """
    struct Ray { vec3 ro; vec3 rd; };
    void advance(inout Ray r, float t) { r.ro += r.rd * t; }
    void mainImage(out vec4 fragColor, in vec2 fragCoord) {
        vec2 uv = fragCoord / iResolution.xy;
        float weights[4];
        for (int i = 0; i < 4; i++) { weights[i] = float(i) * 0.25; }
        Ray r;
        r.ro = vec3(0.0);
        r.rd = normalize(vec3(uv - 0.5, 1.0));
        advance(r, iTime);
        fragColor = vec4(fract(r.ro) * weights[3], 1.0);
    }
    """),

    ("preprocessor defines and ternaries", """
    #define TAU 6.28318530718
    #define REPS 5
    void mainImage(out vec4 fragColor, in vec2 fragCoord) {
        vec2 uv = fragCoord / iResolution.xy;
        float v = 0.0;
        for (int i = 0; i < REPS; i++) {
            v += sin(uv.x * TAU * float(i + 1) + iTime) / float(REPS);
        }
        fragColor = (v > 0.0) ? vec4(v, uv, 1.0) : vec4(-v, uv.yx, 1.0);
    }
    """),

    ("iChannel texture sampling", """
    void mainImage(out vec4 fragColor, in vec2 fragCoord) {
        vec2 uv = fragCoord / iResolution.xy;
        vec4 tex = texture(iChannel0, uv + vec2(iTime * 0.01, 0.0));
        vec4 tex2 = textureLod(iChannel1, uv, 0.0);
        fragColor = mix(tex, tex2, 0.5) * vec4(uv, iChannelResolution[0].x > 0.0 ? 1.0 : 0.5, 1.0);
    }
    """),

    ("iMouse, iDate, iFrame, smoothstep raymarch-lite", """
    float sdSphere(vec3 p, float r) { return length(p) - r; }
    void mainImage(out vec4 fragColor, in vec2 fragCoord) {
        vec2 uv = (2.0 * fragCoord - iResolution.xy) / iResolution.y;
        vec3 ro = vec3(0.0, 0.0, -3.0);
        vec3 rd = normalize(vec3(uv, 1.5));
        float t = 0.0;
        for (int i = 0; i < 32; i++) {
            float d = sdSphere(ro + rd * t - vec3(sin(iTime), cos(iDate.w), 0.0), 1.0);
            if (d < 0.001) break;
            t += d;
        }
        float glow = smoothstep(6.0, 0.0, t) + float(iFrame % 2) * 0.0 + iMouse.x * 0.0;
        fragColor = vec4(vec3(glow), 1.0);
    }
    """),
]
