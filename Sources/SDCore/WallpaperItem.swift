import Foundation

public enum WallpaperKind: String, Codable, Sendable {
    case shader, video, image, web
}

public enum ShaderLanguage: String, Codable, Sendable {
    /// ShaderToy-dialect GLSL, translated at load time.
    case shadertoy
    /// Native Metal Shading Language against the ShaderDesk header.
    case msl
}

/// One wallpaper in the library.
public struct WallpaperItem: Codable, Sendable, Identifiable, Equatable, Hashable {
    public var id: UUID
    public var kind: WallpaperKind
    public var name: String
    /// Shaders: source file name under the store's Shaders/ directory (or a
    /// `builtin:` scheme for embedded shaders). Video/image: file name under
    /// Media/. Web: the page URL.
    public var source: String
    public var language: ShaderLanguage?
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        kind: WallpaperKind,
        name: String,
        source: String,
        language: ShaderLanguage? = nil,
        createdAt: Date = .now
    ) {
        self.id = id
        self.kind = kind
        self.name = name
        self.source = source
        self.language = language
        self.createdAt = createdAt
    }

    public var isBuiltin: Bool { source.hasPrefix("builtin:") }

    // Stable ids so assignments to built-ins survive relaunches.
    public static let builtinAurora = WallpaperItem(
        id: UUID(uuidString: "B0000000-0000-0000-0000-000000000001")!,
        kind: .shader, name: "Aurora", source: "builtin:aurora", language: .msl,
        createdAt: .distantPast
    )
    public static let builtinSpanDiagnostic = WallpaperItem(
        id: UUID(uuidString: "B0000000-0000-0000-0000-000000000002")!,
        kind: .shader, name: "Span Diagnostic", source: "builtin:span-diagnostic", language: .msl,
        createdAt: .distantPast
    )
    public static let builtinGradientGrid = WallpaperItem(
        id: UUID(uuidString: "B0000000-0000-0000-0000-000000000003")!,
        kind: .shader, name: "Gradient Grid", source: "builtin:gradient-grid", language: .msl,
        createdAt: .distantPast
    )
    public static let builtins: [WallpaperItem] = [
        builtinAurora, builtinGradientGrid, builtinSpanDiagnostic,
    ]
}

/// How wallpapers map onto displays.
public struct WallpaperAssignments: Codable, Sendable, Equatable {
    public var mode: MultiDisplayMode
    /// The wallpaper used in cloned/spanned modes, and the fallback in
    /// independent mode for displays with no explicit assignment.
    public var globalItem: UUID?
    /// Independent-mode assignments keyed by stable display UUID. Kept for
    /// disconnected displays so replugging restores them.
    public var perDisplay: [String: UUID]

    public init(
        mode: MultiDisplayMode = .cloned,
        globalItem: UUID? = WallpaperItem.builtinAurora.id,
        perDisplay: [String: UUID] = [:]
    ) {
        self.mode = mode
        self.globalItem = globalItem
        self.perDisplay = perDisplay
    }

    public func item(forDisplay displayID: String) -> UUID? {
        if mode == .independent, let assigned = perDisplay[displayID] { return assigned }
        return globalItem
    }
}
