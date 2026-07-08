import CoreGraphics

/// Pure canvas math: maps a display topology + multi-display mode to the
/// viewport each display renders. Kept free of AppKit so it is testable.
public enum CanvasLayout {
    /// Viewports keyed by screen id.
    public static func viewports(
        for topology: ScreenTopology,
        mode: MultiDisplayMode
    ) -> [String: ViewportInfo] {
        let screens = topology.screens
        guard !screens.isEmpty else { return [:] }

        switch mode {
        case .cloned, .independent:
            return Dictionary(uniqueKeysWithValues: screens.enumerated().map { index, screen in
                (screen.id, ViewportInfo(
                    drawableSize: screen.pixelSize,
                    scale: Float(screen.scale),
                    displayIndex: index,
                    displayCount: screens.count,
                    mode: mode
                ))
            })

        case .spanned:
            // The canvas is the union of all frames, laid out in point space and
            // scaled by the densest display so no display is undersampled.
            let union = topology.unionFrame
            let canvasScale = screens.map(\.scale).max() ?? 1
            let canvasSize = SIMD2(Float(union.width * canvasScale),
                                   Float(union.height * canvasScale))

            return Dictionary(uniqueKeysWithValues: screens.enumerated().map { index, screen in
                // Global AppKit coords are bottom-left origin; the canvas is
                // top-left origin, so flip Y against the union rect.
                let xTL = screen.frame.minX - union.minX
                let yTL = union.maxY - screen.frame.maxY
                return (screen.id, ViewportInfo(
                    drawableSize: screen.pixelSize,
                    scale: Float(screen.scale),
                    canvasSize: canvasSize,
                    originInCanvas: SIMD2(Float(xTL * canvasScale), Float(yTL * canvasScale)),
                    canvasScaleRatio: Float(canvasScale / screen.scale),
                    displayIndex: index,
                    displayCount: screens.count,
                    mode: .spanned
                ))
            })
        }
    }
}
