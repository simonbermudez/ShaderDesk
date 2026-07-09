import CShaderCompiler
import Foundation

/// Translates ShaderToy-dialect GLSL (a `mainImage(out vec4, in vec2)` Image
/// shader) into Metal Shading Language: glslang → SPIR-V → SPIRV-Cross MSL.
///
/// The GLSL prelude binds the ShaderDesk uniform block and defines the
/// ShaderToy globals; its epilogue `main()` lifts `gl_FragCoord` into canvas
/// space (Y-flipped to ShaderToy's bottom-left origin), which is what makes
/// unmodified ShaderToy shaders span multiple monitors seamlessly.
public enum ShaderToyTranslator {
    public struct Output: Sendable, Equatable {
        /// Complete standalone MSL source (SPIRV-Cross generated).
        public var mslSource: String
        /// The fragment function name inside `mslSource` (SPIRV-Cross cleans
        /// `main` to `main0`).
        public var functionName: String
    }

    /// Uniform block layout must match `SDUniforms` (Swift) and the MSL header.
    /// `binding = 0` maps to `[[buffer(0)]]`, iChannelN to `[[texture(N+1)]]`
    /// via SPIRV-Cross's decoration-binding mode.
    static let prelude = """
    #version 450
    layout(std140, set = 0, binding = 0) uniform SDUniformsBlock {
        vec4 uResolution;
        vec4 uCanvas;
        vec4 uTime;
        vec4 uMouse;
        vec4 uDate;
        vec4 uDisplay;
        vec4 uChannelRes[4];
    };
    layout(set = 0, binding = 1) uniform sampler2D iChannel0;
    layout(set = 0, binding = 2) uniform sampler2D iChannel1;
    layout(set = 0, binding = 3) uniform sampler2D iChannel2;
    layout(set = 0, binding = 4) uniform sampler2D iChannel3;
    layout(location = 0) out vec4 sd_fragColor;

    #define iResolution vec3(uCanvas.xy, 1.0)
    #define iTime (uTime.x)
    #define iTimeDelta (uTime.y)
    #define iFrameRate (uTime.z)
    #define iFrame int(uTime.w)
    #define iMouse (uMouse)
    #define iDate (uDate)
    #define iSampleRate 44100.0
    vec3 iChannelResolution[4];
    #line 1
    """

    static let epilogue = """

    void main() {
        iChannelResolution[0] = vec3(uChannelRes[0].xy, 1.0);
        iChannelResolution[1] = vec3(uChannelRes[1].xy, 1.0);
        iChannelResolution[2] = vec3(uChannelRes[2].xy, 1.0);
        iChannelResolution[3] = vec3(uChannelRes[3].xy, 1.0);
        vec2 sd_tl = gl_FragCoord.xy * uResolution.w + uCanvas.zw;
        mainImage(sd_fragColor, vec2(sd_tl.x, uCanvas.y - sd_tl.y));
    }
    """

    /// Features we detect and reject up front with a human-readable message,
    /// rather than letting them fail with a confusing compiler error.
    public static func unsupportedFeature(in source: String) -> String? {
        if source.contains("mainSound") { return "Audio shaders (mainSound) are not supported." }
        if source.contains("mainVR") { return "VR shaders (mainVR) are not supported." }
        if source.contains("samplerCube") { return "Cubemap channels are not supported yet." }
        if !source.contains("mainImage") {
            return "No mainImage(out vec4 fragColor, in vec2 fragCoord) entry point found. Multipass buffer shaders are not supported yet — paste the Image tab only."
        }
        return nil
    }

    public static func translate(_ userSource: String) throws -> Output {
        if let unsupported = unsupportedFeature(in: userSource) {
            throw ShaderCompileError(
                diagnostics: [ShaderDiagnostic(message: unsupported)],
                log: unsupported
            )
        }
        // Swift multiline literals have no trailing newline — keep the user
        // source off the prelude's `#line 1` directive line.
        let spirv = try compileToSPIRV(prelude + "\n" + userSource + epilogue)
        return try crossCompileToMSL(spirv)
    }

    // MARK: - glslang

    private static let processInitialized: Bool = {
        glslang_initialize_process() != 0
    }()

    private static func compileToSPIRV(_ source: String) throws -> [UInt32] {
        guard processInitialized else {
            throw ShaderCompileError(diagnostics: [], log: "glslang failed to initialize")
        }

        return try source.withCString { code in
            var input = glslang_input_t()
            input.language = GLSLANG_SOURCE_GLSL
            input.stage = GLSLANG_STAGE_FRAGMENT
            input.client = GLSLANG_CLIENT_VULKAN
            input.client_version = GLSLANG_TARGET_VULKAN_1_1
            input.target_language = GLSLANG_TARGET_SPV
            input.target_language_version = GLSLANG_TARGET_SPV_1_3
            input.code = code
            input.default_version = 450
            input.default_profile = GLSLANG_NO_PROFILE
            input.messages = GLSLANG_MSG_DEFAULT_BIT
            input.resource = glslang_default_resource()

            guard let shader = glslang_shader_create(&input) else {
                throw ShaderCompileError(diagnostics: [], log: "glslang_shader_create failed")
            }
            defer { glslang_shader_delete(shader) }

            if glslang_shader_preprocess(shader, &input) == 0
                || glslang_shader_parse(shader, &input) == 0 {
                throw shaderError(from: glslang_shader_get_info_log(shader))
            }

            guard let program = glslang_program_create() else {
                throw ShaderCompileError(diagnostics: [], log: "glslang_program_create failed")
            }
            defer { glslang_program_delete(program) }

            glslang_program_add_shader(program, shader)
            let messages = GLSLANG_MSG_SPV_RULES_BIT.rawValue | GLSLANG_MSG_VULKAN_RULES_BIT.rawValue
            if glslang_program_link(program, Int32(messages)) == 0 {
                throw shaderError(from: glslang_program_get_info_log(program))
            }

            glslang_program_SPIRV_generate(program, GLSLANG_STAGE_FRAGMENT)
            let size = glslang_program_SPIRV_get_size(program)
            guard size > 0, let ptr = glslang_program_SPIRV_get_ptr(program) else {
                throw ShaderCompileError(diagnostics: [], log: "SPIR-V generation produced no output")
            }
            return Array(UnsafeBufferPointer(start: ptr, count: size))
        }
    }

    /// glslang logs look like `ERROR: 0:12: 'foo' : undeclared identifier`.
    /// Thanks to the `#line 1` directive after the prelude, reported line
    /// numbers are already relative to the user's source.
    private static func shaderError(from log: UnsafePointer<CChar>?) -> ShaderCompileError {
        let text = log.map { String(cString: $0) } ?? "unknown glslang error"
        var diagnostics: [ShaderDiagnostic] = []
        for rawLine in text.split(separator: "\n") {
            let line = String(rawLine)
            let severity: ShaderDiagnostic.Severity
            if line.hasPrefix("ERROR:") { severity = .error }
            else if line.hasPrefix("WARNING:") { severity = .warning }
            else { continue }

            // "ERROR: 0:<line>: <message>"
            let parts = line.split(separator: ":", maxSplits: 3, omittingEmptySubsequences: false)
            if parts.count == 4, let lineNo = Int(parts[2].trimmingCharacters(in: .whitespaces)) {
                diagnostics.append(ShaderDiagnostic(
                    line: lineNo,
                    message: parts[3].trimmingCharacters(in: .whitespaces),
                    severity: severity
                ))
            } else {
                let message = line.dropFirst(severity == .error ? 6 : 8)
                    .trimmingCharacters(in: .whitespaces)
                if !message.isEmpty, !message.hasPrefix("1 compilation errors") {
                    diagnostics.append(ShaderDiagnostic(message: message, severity: severity))
                }
            }
        }
        return ShaderCompileError(diagnostics: diagnostics, log: text)
    }

    // MARK: - SPIRV-Cross

    private static func crossCompileToMSL(_ spirv: [UInt32]) throws -> Output {
        var context: spvc_context?
        guard spvc_context_create(&context) == SPVC_SUCCESS, let context else {
            throw ShaderCompileError(diagnostics: [], log: "spvc_context_create failed")
        }
        defer { spvc_context_destroy(context) }

        func check(_ result: spvc_result, _ what: String) throws {
            guard result == SPVC_SUCCESS else {
                let detail = spvc_context_get_last_error_string(context).map { String(cString: $0) } ?? what
                throw ShaderCompileError(diagnostics: [ShaderDiagnostic(message: detail)], log: detail)
            }
        }

        var ir: spvc_parsed_ir?
        try check(spvc_context_parse_spirv(context, spirv, spirv.count, &ir), "SPIR-V parse failed")

        var compiler: spvc_compiler?
        try check(spvc_context_create_compiler(context, SPVC_BACKEND_MSL, ir,
                                               SPVC_CAPTURE_MODE_TAKE_OWNERSHIP, &compiler),
                  "MSL compiler creation failed")

        var options: spvc_compiler_options?
        try check(spvc_compiler_create_compiler_options(compiler, &options), "options failed")
        // MSL 3.0 is available on every macOS-14+ device, Intel included.
        spvc_compiler_options_set_uint(options, SPVC_COMPILER_OPTION_MSL_VERSION, 30000)
        // Map GLSL `binding = N` decorations straight to [[buffer/texture(N)]].
        spvc_compiler_options_set_bool(options, SPVC_COMPILER_OPTION_MSL_ENABLE_DECORATION_BINDING, 1)
        spvc_compiler_install_compiler_options(compiler, options)

        var result: UnsafePointer<CChar>?
        try check(spvc_compiler_compile(compiler, &result), "MSL generation failed")
        guard let result else {
            throw ShaderCompileError(diagnostics: [], log: "MSL generation returned no source")
        }

        let entry = spvc_compiler_get_cleansed_entry_point_name(
            compiler, "main", SpvExecutionModelFragment
        ).map { String(cString: $0) } ?? "main0"

        return Output(mslSource: String(cString: result), functionName: entry)
    }
}
