import Combine
import Foundation

/// The wallpaper library: items, display assignments, and settings, persisted
/// as versioned JSON under Application Support. Imported media and shader
/// sources are copied into the store so the library is self-contained (and
/// mirrorable into the screensaver's sandbox container).
@MainActor
public final class LibraryStore: ObservableObject {
    @Published public private(set) var items: [WallpaperItem] = WallpaperItem.builtins
    @Published public var assignments = WallpaperAssignments() {
        didSet { persist(assignments, to: "assignments.json") }
    }
    @Published public var settings = AppSettings() {
        didSet { persist(settings, to: "settings.json") }
    }
    @Published public var playlists: [Playlist] = [] {
        didSet { persist(playlists, to: "playlists.json") }
    }
    @Published public private(set) var playlistStates: [UUID: PlaylistState] = [:] {
        didSet { persist(playlistStates, to: "playlist-state.json") }
    }

    public let rootURL: URL
    public var shadersURL: URL { rootURL.appendingPathComponent("Shaders") }
    public var mediaURL: URL { rootURL.appendingPathComponent("Media") }

    private struct Versioned<T: Codable>: Codable {
        var version: Int
        var payload: T
    }

    public init(rootURL: URL? = nil) {
        self.rootURL = rootURL ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ShaderDesk")
        try? FileManager.default.createDirectory(at: shadersURL, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: mediaURL, withIntermediateDirectories: true)
        load()
    }

    // MARK: - Items

    /// Import a shader source file (.glsl → ShaderToy dialect, .metal → MSL).
    @discardableResult
    public func importShader(name: String, source: String, language: ShaderLanguage) throws -> WallpaperItem {
        let item = WallpaperItem(
            kind: .shader,
            name: name,
            source: "\(UUID().uuidString).\(language == .shadertoy ? "glsl" : "metal")",
            language: language
        )
        try source.write(to: shadersURL.appendingPathComponent(item.source),
                         atomically: true, encoding: .utf8)
        items.append(item)
        persistItems()
        return item
    }

    /// Copy an external media file (video/image) into the library.
    @discardableResult
    public func importMedia(from url: URL, kind: WallpaperKind) throws -> WallpaperItem {
        let fileName = "\(UUID().uuidString)-\(url.lastPathComponent)"
        try FileManager.default.copyItem(at: url, to: mediaURL.appendingPathComponent(fileName))
        let item = WallpaperItem(kind: kind, name: url.deletingPathExtension().lastPathComponent,
                                 source: fileName)
        items.append(item)
        persistItems()
        return item
    }

    @discardableResult
    public func addWebWallpaper(name: String, url: String) -> WallpaperItem {
        let item = WallpaperItem(kind: .web, name: name, source: url)
        items.append(item)
        persistItems()
        return item
    }

    public func remove(_ item: WallpaperItem) {
        guard !item.isBuiltin else { return }
        items.removeAll { $0.id == item.id }
        if assignments.globalItem == item.id {
            assignments.globalItem = WallpaperItem.builtinAurora.id
        }
        assignments.perDisplay = assignments.perDisplay.filter { $0.value != item.id }
        for index in playlists.indices where playlists[index].itemIDs.contains(item.id) {
            playlists[index].itemIDs.removeAll { $0 == item.id }
        }
        switch item.kind {
        case .shader:
            try? FileManager.default.removeItem(at: shadersURL.appendingPathComponent(item.source))
        case .video, .image:
            try? FileManager.default.removeItem(at: mediaURL.appendingPathComponent(item.source))
        case .web:
            break
        }
        persistItems()
    }

    public func rename(_ item: WallpaperItem, to name: String) {
        guard let index = items.firstIndex(where: { $0.id == item.id }), !item.isBuiltin else { return }
        items[index].name = name
        persistItems()
    }

    public func item(withID id: UUID) -> WallpaperItem? {
        items.first { $0.id == id }
    }

    /// Absolute source text location for a non-builtin shader item.
    public func shaderSourceURL(for item: WallpaperItem) -> URL {
        shadersURL.appendingPathComponent(item.source)
    }

    public func mediaFileURL(for item: WallpaperItem) -> URL {
        mediaURL.appendingPathComponent(item.source)
    }

    // MARK: - Playlists

    /// Assignments hold one UUID namespace: a playlist id resolves through its
    /// current position; anything else is a direct item id.
    public func resolveWallpaper(_ ref: UUID?) -> UUID? {
        guard let ref else { return nil }
        guard playlists.contains(where: { $0.id == ref }) else { return ref }
        return currentItemID(inPlaylist: ref)
    }

    public func playlist(withID id: UUID) -> Playlist? {
        playlists.first { $0.id == id }
    }

    /// Pure read — resolving must NEVER write state, or observers that
    /// re-resolve on state changes recurse (this crashed with a stack overflow
    /// once). Writes happen only in add/update/advancePlaylist.
    public func currentItemID(inPlaylist id: UUID) -> UUID? {
        guard let playlist = playlist(withID: id), !playlist.itemIDs.isEmpty else { return nil }
        let state = validatedState(for: playlist)
        return state.order.indices.contains(state.position) ? state.order[state.position] : nil
    }

    /// Step a playlist forward; reshuffles at wrap-around when shuffle is on.
    public func advancePlaylist(_ id: UUID, at date: Date = .now) {
        guard let playlist = playlist(withID: id), !playlist.itemIDs.isEmpty else { return }
        var state = validatedState(for: playlist)
        state.position += 1
        if state.position >= state.order.count {
            state.position = 0
            if playlist.shuffle {
                state.order = playlist.itemIDs.shuffled()
            }
        }
        state.lastAdvance = date
        playlistStates[id] = state
    }

    public func addPlaylist(_ playlist: Playlist) {
        playlists.append(playlist)
        // Seed state now so shuffled order is fixed (currentItemID is a pure
        // read and must return stable results between advances).
        playlistStates[playlist.id] = validatedState(for: playlist)
    }

    public func updatePlaylist(_ playlist: Playlist) {
        guard let index = playlists.firstIndex(where: { $0.id == playlist.id }) else { return }
        playlists[index] = playlist
        playlistStates[playlist.id] = validatedState(for: playlist)
    }

    public func removePlaylist(_ id: UUID) {
        playlists.removeAll { $0.id == id }
        playlistStates.removeValue(forKey: id)
        if assignments.globalItem == id {
            assignments.globalItem = WallpaperItem.builtinAurora.id
        }
        assignments.perDisplay = assignments.perDisplay.filter { $0.value != id }
    }

    /// State whose order matches current membership (handles item add/remove
    /// and shuffle toggling without losing position when possible).
    private func validatedState(for playlist: Playlist) -> PlaylistState {
        let members = Set(playlist.itemIDs)
        if var state = playlistStates[playlist.id] {
            let currentItem = state.order.indices.contains(state.position)
                ? state.order[state.position] : nil
            state.order = state.order.filter { members.contains($0) }
            for id in playlist.itemIDs where !state.order.contains(id) {
                state.order.append(id)
            }
            if !playlist.shuffle { state.order = playlist.itemIDs }
            state.position = currentItem.flatMap { state.order.firstIndex(of: $0) } ?? 0
            return state
        }
        return PlaylistState(order: playlist.shuffle ? playlist.itemIDs.shuffled() : playlist.itemIDs)
    }

    // MARK: - Persistence

    private func load() {
        if let stored: [WallpaperItem] = read("library.json") {
            // Builtins are code-defined; stored copies (if any) are ignored.
            items = WallpaperItem.builtins + stored.filter { !$0.isBuiltin }
        }
        if let stored: WallpaperAssignments = read("assignments.json") {
            assignments = stored
        }
        if let stored: AppSettings = read("settings.json") {
            settings = stored
        }
        if let stored: [Playlist] = read("playlists.json") {
            playlists = stored
        }
        if let stored: [UUID: PlaylistState] = read("playlist-state.json") {
            playlistStates = stored
        }
        // Fix a stable order for any playlist missing state (currentItemID is
        // a pure read; a shuffled order must not be re-rolled per call).
        for playlist in playlists where playlistStates[playlist.id] == nil {
            playlistStates[playlist.id] = validatedState(for: playlist)
        }
    }

    private func persistItems() {
        persist(items.filter { !$0.isBuiltin }, to: "library.json")
    }

    private func read<T: Codable>(_ file: String) -> T? {
        let url = rootURL.appendingPathComponent(file)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return (try? JSONDecoder().decode(Versioned<T>.self, from: data))?.payload
    }

    private func persist<T: Codable>(_ value: T, to file: String) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(Versioned(version: 1, payload: value)) else { return }
        try? data.write(to: rootURL.appendingPathComponent(file), options: .atomic)
    }
}
