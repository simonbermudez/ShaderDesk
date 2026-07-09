import SDCore
import SDEngine
import SDShaderCompiler

/// Resolves a library item to a compilable FragmentProgram. Shared by the
/// engine (live rendering), the thumbnail store, and the saver mirror so they
/// never diverge. Builtins and stored shaders take the same path: parse
/// `// @param` pragmas, inject their defaults as #defines, then compile.
@MainActor
enum ProgramResolver {
    /// Source text + language for a builtin shader item (also used by
    /// "Duplicate as Editable Copy").
    static func builtinSource(for item: WallpaperItem) -> (source: String, language: ShaderLanguage)? {
        switch item.source {
        case "builtin:aurora": (BuiltinShaders.defaultFragment, .msl)
        case "builtin:span-diagnostic": (BuiltinShaders.spanDiagnosticFragment, .msl)
        case "builtin:gradient-grid": (BuiltinShaders.gradientGridFragment, .msl)
        default: nil
        }
    }

    static func program(for item: WallpaperItem, store: LibraryStore) throws -> FragmentProgram {
        let source: String
        let language: ShaderLanguage
        if let builtin = builtinSource(for: item) {
            (source, language) = builtin
        } else {
            guard item.kind == .shader else {
                throw ShaderCompileError(diagnostics: [],
                                         log: "\(item.kind.rawValue) wallpapers aren't supported yet")
            }
            source = try String(contentsOf: store.shaderSourceURL(for: item), encoding: .utf8)
            language = item.language ?? .shadertoy
        }

        // Bake @param defaults so wallpapers/thumbnails match the saved look.
        let params = ShaderParam.parse(from: source)
        let injected = ShaderParam.defineBlock(params) + source
        switch language {
        case .shadertoy:
            let out = try ShaderToyTranslator.translate(injected)
            return FragmentProgram(librarySource: out.mslSource, functionName: out.functionName)
        case .msl:
            return FragmentProgram(msl: injected)
        }
    }
}
