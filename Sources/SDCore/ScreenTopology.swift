import CoreGraphics

/// One active display, as a plain value. Frames are in points, in AppKit's
/// global coordinate space (origin at the bottom-left of the main display).
public struct ScreenInfo: Equatable, Sendable, Identifiable {
    /// Stable display UUID from `DisplayIdentity`.
    public var id: String
    public var displayID: UInt32
    public var frame: CGRect
    public var scale: CGFloat
    public var name: String

    public init(id: String, displayID: UInt32, frame: CGRect, scale: CGFloat, name: String = "") {
        self.id = id
        self.displayID = displayID
        self.frame = frame
        self.scale = scale
        self.name = name
    }

    public var pixelSize: SIMD2<Float> {
        SIMD2(Float(frame.width * scale), Float(frame.height * scale))
    }
}

/// A snapshot of the active display arrangement. Value-typed and equatable so
/// the engine can diff snapshots to reconcile windows on hot-plug.
public struct ScreenTopology: Equatable, Sendable {
    /// Sorted by frame (left-to-right, then bottom-to-top) for a stable
    /// display index across rebuilds.
    public var screens: [ScreenInfo]

    public init(screens: [ScreenInfo]) {
        self.screens = screens.sorted {
            $0.frame.minX != $1.frame.minX ? $0.frame.minX < $1.frame.minX : $0.frame.minY < $1.frame.minY
        }
    }

    /// Union of all screen frames in points (global AppKit coordinates).
    public var unionFrame: CGRect {
        screens.dropFirst().reduce(screens.first?.frame ?? .zero) { $0.union($1.frame) }
    }
}
