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

    /// Gallery shaders (sources live in SDEngine's ShaderGallery). UUIDs are
    /// persisted in assignments — never renumber existing entries.
    private static let galleryDefs: [(uuid: String, name: String, slug: String)] = [
        ("B0000000-0000-0000-0000-000000000011", "Nebula", "nebula"),
        ("B0000000-0000-0000-0000-000000000012", "Silk", "silk"),
        ("B0000000-0000-0000-0000-000000000013", "Lava Lamp", "lava-lamp"),
        ("B0000000-0000-0000-0000-000000000014", "Starfield", "starfield"),
        ("B0000000-0000-0000-0000-000000000015", "Retro Plasma", "retro-plasma"),
        ("B0000000-0000-0000-0000-000000000016", "Stained Glass", "stained-glass"),
        ("B0000000-0000-0000-0000-000000000017", "Dusk Ridges", "dusk-ridges"),
        ("B0000000-0000-0000-0000-000000000018", "Neon Rain", "neon-rain"),
        ("B0000000-0000-0000-0000-000000000019", "Mesh Flow", "mesh-flow"),
        ("B0000000-0000-0000-0000-00000000001A", "Bokeh", "bokeh"),
    ]

    /// Second batch, styled after Apple's own design language (sources in
    /// SDEngine's ShaderGalleryApple). Continues the UUID sequence.
    private static let galleryDefsApple: [(uuid: String, name: String, slug: String)] = [
        ("B0000000-0000-0000-0000-00000000001B", "Spectrum Ribbon", "spectrum-ribbon"),
        ("B0000000-0000-0000-0000-00000000001C", "Liquid Chrome", "liquid-chrome"),
        ("B0000000-0000-0000-0000-00000000001D", "Soft Orb", "soft-orb"),
        ("B0000000-0000-0000-0000-00000000001E", "Glass Aurora", "glass-aurora"),
        ("B0000000-0000-0000-0000-00000000001F", "Prism Flow", "prism-flow"),
        ("B0000000-0000-0000-0000-000000000020", "Frosted Bloom", "frosted-bloom"),
        ("B0000000-0000-0000-0000-000000000021", "Deep Spectrum", "deep-spectrum"),
        ("B0000000-0000-0000-0000-000000000022", "Satin Wave", "satin-wave"),
        ("B0000000-0000-0000-0000-000000000023", "Halo Glow", "halo-glow"),
        ("B0000000-0000-0000-0000-000000000024", "Vapor Peaks", "vapor-peaks"),
    ]

    public static let builtins: [WallpaperItem] =
        [builtinAurora, builtinGradientGrid]
        + galleryDefs.map { def in
            WallpaperItem(
                id: UUID(uuidString: def.uuid)!,
                kind: .shader, name: def.name, source: "builtin:\(def.slug)",
                language: .msl, createdAt: .distantPast
            )
        }
        + galleryDefsApple.map { def in
            WallpaperItem(
                id: UUID(uuidString: def.uuid)!,
                kind: .shader, name: def.name, source: "builtin:\(def.slug)",
                language: .msl, createdAt: .distantPast
            )
        }
        + [builtinSpanDiagnostic]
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
