import Foundation

/// Manifest inside a `.shaderdesk` document package (a directory bundle).
/// The package holds the manifest, the shader source, and a thumbnail so
/// shaders can be shared as single files.
public struct ShaderManifest: Codable, Sendable {
    public var version: Int
    public var name: String
    public var author: String?
    public var language: ShaderLanguage
    public var sourceFile: String

    public init(version: Int = 1, name: String, author: String? = nil,
                language: ShaderLanguage, sourceFile: String) {
        self.version = version
        self.name = name
        self.author = author
        self.language = language
        self.sourceFile = sourceFile
    }
}

/// Reads/writes `.shaderdesk` packages. The document is a plain directory:
///   Name.shaderdesk/
///     manifest.json
///     shader.glsl | shader.metal
///     thumbnail.png (optional)
public enum ShaderDocument {
    public static let pathExtension = "shaderdesk"

    public static func write(
        name: String,
        source: String,
        language: ShaderLanguage,
        thumbnailPNG: Data?,
        to url: URL
    ) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: url.path) { try fm.removeItem(at: url) }
        try fm.createDirectory(at: url, withIntermediateDirectories: true)

        let sourceFile = language == .msl ? "shader.metal" : "shader.glsl"
        try source.write(to: url.appendingPathComponent(sourceFile), atomically: true, encoding: .utf8)

        let manifest = ShaderManifest(name: name, language: language, sourceFile: sourceFile)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(manifest).write(to: url.appendingPathComponent("manifest.json"))

        if let thumbnailPNG {
            try thumbnailPNG.write(to: url.appendingPathComponent("thumbnail.png"))
        }
    }

    public struct Loaded: Sendable {
        public var name: String
        public var source: String
        public var language: ShaderLanguage
    }

    public static func read(from url: URL) throws -> Loaded {
        let manifestData = try Data(contentsOf: url.appendingPathComponent("manifest.json"))
        let manifest = try JSONDecoder().decode(ShaderManifest.self, from: manifestData)
        let source = try String(
            contentsOf: url.appendingPathComponent(manifest.sourceFile), encoding: .utf8
        )
        return Loaded(name: manifest.name, source: source, language: manifest.language)
    }
}
