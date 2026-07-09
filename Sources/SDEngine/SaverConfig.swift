import Foundation

/// The minimal, self-contained config the screensaver reads. The (non-sandboxed)
/// app resolves the active wallpaper — translating any ShaderToy GLSL to MSL —
/// and writes this so the sandboxed saver needs only SDEngine, never the
/// glslang/SPIRV-Cross toolchain.
public struct SaverConfig: Codable, Sendable {
    public enum Content: Codable, Sendable {
        case shader(librarySource: String, functionName: String)
        case video(fileName: String)
        case image(fileName: String)
    }

    public var version: Int
    public var content: Content

    public init(version: Int = 1, content: Content) {
        self.version = version
        self.content = content
    }

    public static let fileName = "saver-config.json"
}
