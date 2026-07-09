import AppKit
import SwiftUI
import SDCore
import SDEngine

/// Live MTKView preview of the program being edited (own clock, independent
/// of the desktop engine).
struct ShaderPreviewView: NSViewRepresentable {
    var program: FragmentProgram?

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> PreviewHostView {
        let host = PreviewHostView()
        if let renderer = try? ShaderRenderer(clock: context.coordinator.clock) {
            renderer.attach(to: host)
            host.renderer = renderer
        }
        return host
    }

    func updateNSView(_ host: PreviewHostView, context: Context) {
        guard let program, program != context.coordinator.lastProgram else { return }
        do {
            try host.renderer?.compile(program)
            context.coordinator.lastProgram = program
        } catch {
            // Editor surfaces diagnostics; keep last good preview frame.
        }
    }

    @MainActor
    final class Coordinator {
        let clock = RenderClock()
        var lastProgram: FragmentProgram?
    }
}

final class PreviewHostView: NSView {
    var renderer: ShaderRenderer?

    override func layout() {
        super.layout()
        let scale = window?.backingScaleFactor ?? 2
        renderer?.update(viewport: ViewportInfo(
            drawableSize: SIMD2(Float(bounds.width * scale), Float(bounds.height * scale)),
            scale: Float(scale)
        ))
    }
}
