import Combine
import Foundation
import SDCore
import SDEngine
import SDShaderCompiler

/// Model for one open shader editor: source text, params, debounced
/// compilation, diagnostics, and save-through to the library + live desktop.
@MainActor
final class EditorState: ObservableObject {
    let itemID: UUID
    let language: ShaderLanguage

    @Published var source: String {
        didSet { sourceEdited() }
    }
    @Published var params: [ShaderParam] = [] {
        didSet { if params != oldValue { scheduleCompile() } }
    }
    @Published private(set) var diagnostics: [ShaderDiagnostic] = []
    @Published private(set) var compiledProgram: FragmentProgram?
    @Published private(set) var isDirty = false

    private let store: LibraryStore
    private let engine: EngineController
    private var compileTask: Task<Void, Never>?

    init?(itemID: UUID, store: LibraryStore, engine: EngineController) {
        guard let item = store.item(withID: itemID), item.kind == .shader, !item.isBuiltin,
              let text = try? String(contentsOf: store.shaderSourceURL(for: item), encoding: .utf8)
        else { return nil }
        self.itemID = itemID
        self.language = item.language ?? .shadertoy
        self.store = store
        self.engine = engine
        source = text
        params = ShaderParam.parse(from: text)
        compileNow()
    }

    var itemName: String {
        store.item(withID: itemID)?.name ?? "Shader"
    }

    private func sourceEdited() {
        isDirty = true
        // Re-read pragmas but keep live slider values for params that persist.
        let fresh = ShaderParam.parse(from: source)
        let existing = Dictionary(uniqueKeysWithValues: params.map { ($0.name, $0.value) })
        params = fresh.map { p in
            var p = p
            if let live = existing[p.name], live >= p.min, live <= p.max { p.value = live }
            return p
        }
        scheduleCompile()
    }

    func paramChanged() {
        isDirty = true
        scheduleCompile()
    }

    private func scheduleCompile() {
        compileTask?.cancel()
        compileTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.compileNow()
        }
    }

    private func compileNow() {
        let injected = ShaderParam.defineBlock(params) + source
        do {
            let program: FragmentProgram
            switch language {
            case .shadertoy:
                let out = try ShaderToyTranslator.translate(injected)
                program = FragmentProgram(librarySource: out.mslSource, functionName: out.functionName)
            case .msl:
                program = FragmentProgram(msl: injected)
                if let device = MTLCreateSystemDefaultDeviceCached() {
                    // Validate eagerly so MSL diagnostics surface with user lines.
                    _ = try MSLCompiler.makeLibrary(
                        device: device,
                        source: program.librarySource,
                        userLineOffset: program.userLineOffset + ShaderParam.defineBlock(params)
                            .reduce(into: 0) { if $1 == "\n" { $0 += 1 } }
                    )
                }
            }
            diagnostics = []
            compiledProgram = program
        } catch let error as ShaderCompileError {
            diagnostics = adjustLines(error.diagnostics)
        } catch {
            diagnostics = [ShaderDiagnostic(message: error.localizedDescription)]
        }
    }

    /// GLSL diagnostics count the injected #define block; shift back to user lines.
    private func adjustLines(_ diagnostics: [ShaderDiagnostic]) -> [ShaderDiagnostic] {
        let offset = ShaderParam.defineBlock(params).reduce(into: 0) { if $1 == "\n" { $0 += 1 } }
        guard offset > 0 else { return diagnostics }
        return diagnostics.map { d in
            var d = d
            if let line = d.line { d.line = max(1, line - offset) }
            return d
        }
    }

    func save() {
        guard let item = store.item(withID: itemID) else { return }
        source = ShaderParam.updatingDefaults(in: source, params: params)
        do {
            try source.write(to: store.shaderSourceURL(for: item), atomically: true, encoding: .utf8)
            isDirty = false
            engine.invalidateProgram(for: itemID)
            NotificationCenter.default.post(name: .shaderDidChange, object: itemID)
        } catch {
            diagnostics = [ShaderDiagnostic(message: "Save failed: \(error.localizedDescription)")]
        }
    }

    /// Render a PNG thumbnail of the current program (nil if it won't compile).
    func thumbnailPNG(width: Int = 480, height: Int = 300) -> Data? {
        guard let program = compiledProgram,
              let image = try? OffscreenRenderer.render(program, width: width, height: height, time: 8) else {
            return nil
        }
        return pngData(from: image)
    }

    /// Export the current shader as a shareable `.shaderdesk` package.
    func export(to url: URL) {
        source = ShaderParam.updatingDefaults(in: source, params: params)
        do {
            try ShaderDocument.write(
                name: itemName, source: source, language: language,
                thumbnailPNG: thumbnailPNG(), to: url
            )
        } catch {
            diagnostics = [ShaderDiagnostic(message: "Export failed: \(error.localizedDescription)")]
        }
    }
}

import AppKit

private func pngData(from image: OffscreenRenderer.Image) -> Data? {
    guard let provider = CGDataProvider(data: Data(image.bgra) as CFData),
          let cgImage = CGImage(
            width: image.width, height: image.height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: image.width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue
                                     | CGBitmapInfo.byteOrder32Little.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
          ) else { return nil }
    let rep = NSBitmapImageRep(cgImage: cgImage)
    return rep.representation(using: .png, properties: [:])
}

import Metal

/// One shared device lookup for editor validation compiles.
private nonisolated(unsafe) let sharedDevice: (any MTLDevice)? = MTLCreateSystemDefaultDevice()
func MTLCreateSystemDefaultDeviceCached() -> (any MTLDevice)? { sharedDevice }
