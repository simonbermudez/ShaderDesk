import SDCore
import SDEngine
import SDShaderCompiler

/// Resolves a library item to a compilable FragmentProgram. Shared by the
/// engine (live rendering) and the thumbnail store so the two never diverge.
@MainActor
enum ProgramResolver {
    static func program(for item: WallpaperItem, store: LibraryStore) throws -> FragmentProgram {
        switch item.source {
        case "builtin:aurora": return .default
        case "builtin:span-diagnostic": return .spanDiagnostic
        default: break
        }
        guard item.kind == .shader else {
            throw ShaderCompileError(diagnostics: [],
                                     log: "\(item.kind.rawValue) wallpapers aren't supported yet")
        }
        let source = try String(contentsOf: store.shaderSourceURL(for: item), encoding: .utf8)
        // Bake @param defaults so thumbnails match the saved look.
        let params = ShaderParam.parse(from: source)
        let injected = ShaderParam.defineBlock(params) + source
        switch item.language ?? .shadertoy {
        case .shadertoy:
            let out = try ShaderToyTranslator.translate(injected)
            return FragmentProgram(librarySource: out.mslSource, functionName: out.functionName)
        case .msl:
            return FragmentProgram(msl: injected)
        }
    }
}
