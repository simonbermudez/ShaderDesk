import Foundation
import SDCore
import SDEngine

/// Mirrors the active wallpaper into the legacyScreenSaver sandbox container so
/// the `.saver` bundle (which cannot read our Application Support directory) can
/// display it. Shaders are pre-translated to MSL here; video/image files are
/// copied in. Run on every relevant library change.
@MainActor
enum SaverContentMirror {
    /// legacyScreenSaver's container home; the saver sees this as its `~`.
    static var containerRoot: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Containers/com.apple.ScreenSaver.Engine.legacyScreenSaver")
            .appendingPathComponent("Data/Library/Application Support/ShaderDesk")
    }

    static func sync(store: LibraryStore) {
        let root = containerRoot
        let media = root.appendingPathComponent("Media")
        try? FileManager.default.createDirectory(at: media, withIntermediateDirectories: true)

        let itemID = store.resolveWallpaper(store.assignments.globalItem)
            ?? WallpaperItem.builtinAurora.id
        guard let item = store.item(withID: itemID) else { return }

        let content: SaverConfig.Content
        switch item.kind {
        case .shader:
            guard let program = try? ProgramResolver.program(for: item, store: store) else { return }
            content = .shader(librarySource: program.librarySource, functionName: program.functionName)
        case .video:
            copyMedia(store.mediaFileURL(for: item), to: media)
            content = .video(fileName: item.source)
        case .image:
            copyMedia(store.mediaFileURL(for: item), to: media)
            content = .image(fileName: item.source)
        case .web:
            return   // WKWebView doesn't render reliably in legacyScreenSaver
        }

        let config = SaverConfig(content: content)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        if let data = try? encoder.encode(config) {
            try? data.write(to: root.appendingPathComponent(SaverConfig.fileName), options: .atomic)
        }
    }

    private static func copyMedia(_ source: URL, to mediaDir: URL) {
        let dest = mediaDir.appendingPathComponent(source.lastPathComponent)
        // Skip if already mirrored with the same size (cheap change check).
        if let a = try? source.resourceValues(forKeys: [.fileSizeKey]).fileSize,
           let b = try? dest.resourceValues(forKeys: [.fileSizeKey]).fileSize, a == b { return }
        try? FileManager.default.removeItem(at: dest)
        try? FileManager.default.copyItem(at: source, to: dest)
    }
}
