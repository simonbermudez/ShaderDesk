import AppKit
import MetalKit
import SDCore

/// Renders a runtime-compiled Metal fragment shader with an MTKView.
@MainActor
public final class ShaderRenderer: NSObject, WallpaperRenderer {
    public enum Error: Swift.Error, LocalizedError {
        case noMetalDevice
        case missingEntryPoint(String)

        public var errorDescription: String? {
            switch self {
            case .noMetalDevice: "No Metal device available"
            case .missingEntryPoint(let name): "Shader is missing entry point '\(name)'"
            }
        }
    }

    private static let pixelFormat = MTLPixelFormat.bgra8Unorm

    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let clock: RenderClock

    private var pipelineState: MTLRenderPipelineState?
    private var vertexFunction: MTLFunction?
    private var mtkView: MTKView?
    private var viewDelegate: Delegate?

    private var viewport: ViewportInfo = .zero
    private var targetFPS: Int = 60
    private var contentScale: CGFloat?
    private var lastSampleTime: Double = 0
    private var frameIndex: UInt64 = 0

    public init(clock: RenderClock, device: MTLDevice? = nil) throws {
        guard let device = device ?? MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else {
            throw Error.noMetalDevice
        }
        self.device = device
        self.commandQueue = queue
        self.clock = clock
    }

    /// Compile a fragment program into the active pipeline. Throws with the
    /// Metal compiler log on failure; the previous pipeline keeps drawing
    /// until a new one is ready. Vertex and fragment functions may come from
    /// different MTLLibraries (Metal allows this), so translated ShaderToy
    /// sources don't have to merge with our header.
    public func compile(_ program: FragmentProgram) throws {
        if vertexFunction == nil {
            let vertexLibrary = try device.makeLibrary(source: BuiltinShaders.mslHeader, options: nil)
            vertexFunction = vertexLibrary.makeFunction(name: "sd_vertex_main")
        }
        guard let vertexFn = vertexFunction else {
            throw Error.missingEntryPoint("sd_vertex_main")
        }
        let library = try device.makeLibrary(source: program.librarySource, options: nil)
        guard let fragmentFn = library.makeFunction(name: program.functionName) else {
            throw Error.missingEntryPoint(program.functionName)
        }

        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertexFn
        descriptor.fragmentFunction = fragmentFn
        descriptor.colorAttachments[0].pixelFormat = Self.pixelFormat
        pipelineState = try device.makeRenderPipelineState(descriptor: descriptor)
    }

    // MARK: WallpaperRenderer

    public func attach(to host: NSView) {
        detach()
        let view = MTKView(frame: host.bounds, device: device)
        view.colorPixelFormat = Self.pixelFormat
        view.preferredFramesPerSecond = targetFPS
        view.autoresizingMask = [.width, .height]
        view.framebufferOnly = true
        view.layer?.isOpaque = true
        let delegate = Delegate(owner: self)
        view.delegate = delegate
        viewDelegate = delegate
        host.addSubview(view)
        mtkView = view
    }

    public func detach() {
        mtkView?.removeFromSuperview()
        mtkView = nil
        viewDelegate = nil
    }

    public func setPaused(_ paused: Bool) {
        // A renderer paused before its first frame would sit black until
        // resumed (visible for a moment when its display is uncovered) —
        // render one frame first so pause always freezes real content.
        if paused, frameIndex == 0, let view = mtkView, pipelineState != nil {
            view.draw()
        }
        mtkView?.isPaused = paused
    }

    public func setTargetFPS(_ fps: Int) {
        targetFPS = fps
        mtkView?.preferredFramesPerSecond = fps
    }

    public func setContentScale(_ scale: CGFloat) {
        contentScale = scale
        if let view = mtkView, let window = view.window {
            let native = window.backingScaleFactor
            view.drawableSize = CGSize(width: view.bounds.width * min(scale, native),
                                       height: view.bounds.height * min(scale, native))
        }
    }

    public func update(viewport: ViewportInfo) {
        self.viewport = viewport
    }

    // MARK: Drawing

    private func draw(in view: MTKView) {
        guard let pipelineState,
              let descriptor = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable,
              let commandBuffer = commandQueue.makeCommandBuffer(),
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) else { return }

        let now = clock.currentTime
        let delta = lastSampleTime == 0 ? 0 : max(0, now - lastSampleTime)
        lastSampleTime = now
        frameIndex &+= 1

        // Keep the viewport's drawable size honest even before topology plumbing runs.
        var vp = viewport
        let size = SIMD2(Float(view.drawableSize.width), Float(view.drawableSize.height))
        if vp.drawableSize == .zero {
            vp.drawableSize = size
            vp.canvasSize = size
        }

        var uniforms = SDUniforms(
            viewport: vp,
            time: Float(now),
            timeDelta: Float(delta),
            frameRate: Float(targetFPS),
            frameIndex: frameIndex
        )

        encoder.setRenderPipelineState(pipelineState)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<SDUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    /// MTKView calls its delegate on the main thread (internal display-link
    /// driven redraw); `assumeIsolated` bridges that guarantee into Swift 6.
    @MainActor
    private final class Delegate: NSObject, MTKViewDelegate {
        weak var owner: ShaderRenderer?

        init(owner: ShaderRenderer) {
            self.owner = owner
        }

        nonisolated func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        nonisolated func draw(in view: MTKView) {
            MainActor.assumeIsolated {
                owner?.draw(in: view)
            }
        }
    }
}
