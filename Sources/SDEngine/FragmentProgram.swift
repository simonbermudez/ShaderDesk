import Foundation

/// A compilable wallpaper fragment shader: a complete MSL library source plus
/// the fragment function's name within it.
///
/// Two producers: native MSL fragments get the shared header prepended and use
/// the fixed `sd_fragment_main` entry point; ShaderToy-translated sources are
/// standalone (SPIRV-Cross emits everything) with their own entry name.
public struct FragmentProgram: Sendable, Equatable {
    public var librarySource: String
    public var functionName: String
    /// Lines the user's source is offset by within `librarySource` (for
    /// mapping Metal compiler diagnostics back to user lines).
    public var userLineOffset: Int

    /// A native-MSL fragment using the ShaderDesk header and uniform contract.
    public init(msl fragmentSource: String) {
        let header = BuiltinShaders.mslHeader + "\n"
        librarySource = header + fragmentSource
        functionName = "sd_fragment_main"
        userLineOffset = header.reduce(into: 0) { if $1 == "\n" { $0 += 1 } }
    }

    /// A pre-translated standalone library (ShaderToy path).
    public init(librarySource: String, functionName: String) {
        self.librarySource = librarySource
        self.functionName = functionName
        userLineOffset = 0
    }

    public static let `default` = FragmentProgram(msl: BuiltinShaders.defaultFragment)
    public static let spanDiagnostic = FragmentProgram(msl: BuiltinShaders.spanDiagnosticFragment)
}
