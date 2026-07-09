import AppKit
import Combine
import SDCore
import SDEngine

/// Renders and caches library thumbnails off the main thread. Keyed by item id;
/// invalidated by the caller when a shader is edited.
@MainActor
final class ThumbnailStore: ObservableObject {
    @Published private(set) var images: [UUID: NSImage] = [:]
    private var inFlight: Set<UUID> = []
    private let store: LibraryStore

    private var sink: AnyCancellable?

    init(store: LibraryStore) {
        self.store = store
        // Drop cached thumbnails for removed items.
        sink = store.$items.sink { [weak self] items in
            guard let self else { return }
            let live = Set(items.map(\.id))
            self.images = self.images.filter { live.contains($0.key) }
        }
        // Drop the thumbnail for a shader that was just saved in the editor.
        NotificationCenter.default.addObserver(
            forName: .shaderDidChange, object: nil, queue: .main
        ) { [weak self] note in
            guard let id = note.object as? UUID else { return }
            MainActor.assumeIsolated { self?.images.removeValue(forKey: id) }
        }
    }

    func thumbnail(for item: WallpaperItem) -> NSImage? {
        if let image = images[item.id] { return image }
        request(item)
        return nil
    }

    func invalidate(_ itemID: UUID) {
        images.removeValue(forKey: itemID)
    }

    private func request(_ item: WallpaperItem) {
        guard item.kind == .shader, !inFlight.contains(item.id) else { return }
        // Resolve on-main (touches the @MainActor store), then hand the
        // Sendable program to a background task for the GPU render + encode.
        guard let program = try? ProgramResolver.program(for: item, store: store) else { return }
        inFlight.insert(item.id)
        let id = item.id
        Task.detached(priority: .utility) {
            let png = Self.renderPNG(program: program)
            await MainActor.run {
                self.inFlight.remove(id)
                if let png, let image = NSImage(data: png) {
                    self.images[id] = image
                }
            }
        }
    }

    /// Runs off-main: render offscreen, encode PNG.
    private nonisolated static func renderPNG(program: FragmentProgram) -> Data? {
        guard let image = try? OffscreenRenderer.render(program, width: 320, height: 200, time: 6) else {
            return nil
        }
        guard let provider = CGDataProvider(data: Data(image.bgra) as CFData),
              let cg = CGImage(
                width: image.width, height: image.height, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue
                                         | CGBitmapInfo.byteOrder32Little.rawValue),
                provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
              ) else { return nil }
        return NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
    }
}

extension Notification.Name {
    /// Posted with the item id when a shader's source is saved.
    static let shaderDidChange = Notification.Name("com.shaderdesk.shaderDidChange")
}
