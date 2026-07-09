import Metal
import SDCore

/// Renders a FragmentProgram to an offscreen texture and returns BGRA8 pixels.
/// Used for shader thumbnails and headless verification.
public enum OffscreenRenderer {
    public struct Image: Sendable {
        public var width: Int
        public var height: Int
        public var bgra: [UInt8]
    }

    public enum Error: Swift.Error { case noDevice, pipelineFailed, encodeFailed }

    public static func render(
        _ program: FragmentProgram,
        width: Int,
        height: Int,
        time: Float = 0,
        device: (any MTLDevice)? = nil
    ) throws -> Image {
        guard let device = device ?? MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else { throw Error.noDevice }

        let vertexLib = try device.makeLibrary(source: BuiltinShaders.mslHeader, options: nil)
        let fragLib = try device.makeLibrary(source: program.librarySource, options: nil)
        guard let vertexFn = vertexLib.makeFunction(name: "sd_vertex_main"),
              let fragmentFn = fragLib.makeFunction(name: program.functionName) else {
            throw Error.pipelineFailed
        }

        let pipelineDesc = MTLRenderPipelineDescriptor()
        pipelineDesc.vertexFunction = vertexFn
        pipelineDesc.fragmentFunction = fragmentFn
        pipelineDesc.colorAttachments[0].pixelFormat = .bgra8Unorm
        let pipeline = try device.makeRenderPipelineState(descriptor: pipelineDesc)

        let texDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false
        )
        texDesc.usage = [.renderTarget, .shaderRead]
        texDesc.storageMode = .managed
        guard let texture = device.makeTexture(descriptor: texDesc) else { throw Error.encodeFailed }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        pass.colorAttachments[0].storeAction = .store

        var uniforms = SDUniforms(
            viewport: ViewportInfo(
                drawableSize: SIMD2(Float(width), Float(height)), scale: 1
            ),
            time: time, timeDelta: 1.0 / 60, frameRate: 60, frameIndex: UInt64(time * 60)
        )

        guard let commandBuffer = queue.makeCommandBuffer(),
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            throw Error.encodeFailed
        }
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<SDUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()

        if let blit = commandBuffer.makeBlitCommandEncoder() {
            blit.synchronize(resource: texture)
            blit.endEncoding()
        }
        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()

        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        texture.getBytes(&pixels, bytesPerRow: width * 4,
                         from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        return Image(width: width, height: height, bgra: pixels)
    }
}
