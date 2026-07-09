// ShaderDesk self-test runner.
//
// Xcode (and therefore XCTest/swift-testing) is not required on dev machines —
// only the Command Line Tools. This executable fills the gap: `swift run
// sd-selftest` runs every registered check and exits non-zero on failure.
// Later phases register shader-corpus and policy checks here.

import CoreGraphics
import Foundation
import ImageIO
import Metal
import SDCore
import SDEngine
import SDShaderCompiler

struct Check {
    let name: String
    let run: () throws -> Void
}

struct Failure: Error, CustomStringConvertible {
    let message: String
    var description: String { message }
}

func expect(_ condition: Bool, _ message: @autoclosure () -> String) throws {
    if !condition { throw Failure(message: message()) }
}

var checks: [Check] = []

// MARK: - Thumbnail dump mode (dev utility)
// `swift run sd-selftest --dump-thumbs <dir>` renders every builtin to PNG.

if let flagIndex = CommandLine.arguments.firstIndex(of: "--dump-thumbs"),
   flagIndex + 1 < CommandLine.arguments.count {
    let dir = URL(fileURLWithPath: CommandLine.arguments[flagIndex + 1])
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    guard let device = MTLCreateSystemDefaultDevice() else { exit(1) }
    for item in WallpaperItem.builtins {
        guard let source = BuiltinShaders.source(forBuiltin: item.source) else { continue }
        let params = ShaderParam.parse(from: source)
        let program = FragmentProgram(msl: ShaderParam.defineBlock(params) + source)
        guard let image = try? OffscreenRenderer.render(program, width: 480, height: 300,
                                                        time: 6, device: device) else {
            print("RENDER FAILED: \(item.name)")
            continue
        }
        var bgra = image.bgra
        let ctx = CGContext(data: &bgra, width: image.width, height: image.height,
                            bitsPerComponent: 8, bytesPerRow: image.width * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                                | CGBitmapInfo.byteOrder32Little.rawValue)!
        if let cg = ctx.makeImage() {
            let dest = dir.appendingPathComponent("\(item.name.replacingOccurrences(of: " ", with: "-")).png")
            if let dst = CGImageDestinationCreateWithURL(dest as CFURL, "public.png" as CFString, 1, nil) {
                CGImageDestinationAddImage(dst, cg, nil)
                CGImageDestinationFinalize(dst)
            }
        }
    }
    print("thumbnails written to \(dir.path)")
    exit(0)
}

// MARK: - SDCore

checks.append(Check(name: "MultiDisplayMode raw values are stable") {
    // Raw values are persisted in JSON and passed to shaders — they must not change.
    try expect(MultiDisplayMode.cloned.rawValue == 0, "cloned != 0")
    try expect(MultiDisplayMode.independent.rawValue == 1, "independent != 1")
    try expect(MultiDisplayMode.spanned.rawValue == 2, "spanned != 2")
})

// MARK: - Canvas layout

checks.append(Check(name: "Spanned canvas: two same-DPI screens side by side") {
    // 2560x1440@1x at x=0, 1920x1080@1x to its right, bottoms aligned.
    let a = ScreenInfo(id: "A", displayID: 1, frame: CGRect(x: 0, y: 0, width: 2560, height: 1440), scale: 1)
    let b = ScreenInfo(id: "B", displayID: 2, frame: CGRect(x: 2560, y: 0, width: 1920, height: 1080), scale: 1)
    let vp = CanvasLayout.viewports(for: ScreenTopology(screens: [a, b]), mode: .spanned)

    try expect(vp["A"]!.canvasSize == SIMD2(4480, 1440), "canvas \(vp["A"]!.canvasSize)")
    try expect(vp["A"]!.originInCanvas == SIMD2(0, 0), "A origin \(vp["A"]!.originInCanvas)")
    // B is shorter; its top edge sits 360pt below the canvas top (1440-1080).
    try expect(vp["B"]!.originInCanvas == SIMD2(2560, 360), "B origin \(vp["B"]!.originInCanvas)")
    try expect(vp["A"]!.canvasScaleRatio == 1 && vp["B"]!.canvasScaleRatio == 1, "ratios")
})

checks.append(Check(name: "Spanned canvas: mixed DPI uses densest scale") {
    // Retina laptop 1512x982@2x left of a 1920x1080@1x monitor.
    let laptop = ScreenInfo(id: "L", displayID: 1, frame: CGRect(x: 0, y: 0, width: 1512, height: 982), scale: 2)
    let ext = ScreenInfo(id: "E", displayID: 2, frame: CGRect(x: 1512, y: 0, width: 1920, height: 1080), scale: 1)
    let vp = CanvasLayout.viewports(for: ScreenTopology(screens: [laptop, ext]), mode: .spanned)

    // Canvas laid out at 2x: (1512+1920, max(982,1080)) * 2.
    try expect(vp["L"]!.canvasSize == SIMD2(6864, 2160), "canvas \(vp["L"]!.canvasSize)")
    // Laptop top edge is 98pt below canvas top → 196 canvas px.
    try expect(vp["L"]!.originInCanvas == SIMD2(0, 196), "L origin \(vp["L"]!.originInCanvas)")
    try expect(vp["L"]!.canvasScaleRatio == 1, "L ratio \(vp["L"]!.canvasScaleRatio)")
    // External starts at 1512pt → 3024 canvas px, and samples 2 canvas px per drawable px.
    try expect(vp["E"]!.originInCanvas == SIMD2(3024, 0), "E origin \(vp["E"]!.originInCanvas)")
    try expect(vp["E"]!.canvasScaleRatio == 2, "E ratio \(vp["E"]!.canvasScaleRatio)")
})

checks.append(Check(name: "Cloned/independent viewports are self-canvases") {
    let a = ScreenInfo(id: "A", displayID: 1, frame: CGRect(x: 0, y: 0, width: 1512, height: 982), scale: 2)
    let vp = CanvasLayout.viewports(for: ScreenTopology(screens: [a]), mode: .cloned)["A"]!
    try expect(vp.drawableSize == SIMD2(3024, 1964), "drawable \(vp.drawableSize)")
    try expect(vp.canvasSize == vp.drawableSize && vp.originInCanvas == .zero, "canvas mismatch")
})

checks.append(Check(name: "Topology sorts screens stably left-to-right") {
    let right = ScreenInfo(id: "R", displayID: 2, frame: CGRect(x: 1000, y: 0, width: 500, height: 500), scale: 1)
    let left = ScreenInfo(id: "L", displayID: 1, frame: CGRect(x: -500, y: 0, width: 500, height: 500), scale: 1)
    let topo = ScreenTopology(screens: [right, left])
    try expect(topo.screens.map(\.id) == ["L", "R"], "order \(topo.screens.map(\.id))")
    let vp = CanvasLayout.viewports(for: topo, mode: .independent)
    try expect(vp["L"]!.displayIndex == 0 && vp["R"]!.displayIndex == 1, "indices")
})

// MARK: - Saver config

checks.append(Check(name: "SaverConfig round-trips and compiles offscreen") {
    guard let device = MTLCreateSystemDefaultDevice() else { return }
    // A shader config carrying MSL the saver would render.
    let program = FragmentProgram.default
    let config = SaverConfig(content: .shader(
        librarySource: program.librarySource, functionName: program.functionName))
    let data = try JSONEncoder().encode(config)
    let decoded = try JSONDecoder().decode(SaverConfig.self, from: data)
    guard case let .shader(source, function) = decoded.content else {
        throw Failure(message: "content not a shader after round-trip")
    }
    // The saver compiles the library and renders — verify that path.
    _ = try OffscreenRenderer.render(
        FragmentProgram(librarySource: source, functionName: function),
        width: 64, height: 64, device: device)
})

// MARK: - Power policy

checks.append(Check(name: "PowerPolicy: AC full speed, battery throttles") {
    let settings = PowerSettings()
    let ac = PowerPolicy.directive(state: PowerState(onBattery: false),
                                   occluded: false, settings: settings)
    try expect(!ac.paused && ac.fps == 60 && ac.scale == 1, "AC directive wrong: \(ac)")

    let battery = PowerPolicy.directive(
        state: PowerState(onBattery: true, batteryFraction: 0.8),
        occluded: false, settings: settings)
    try expect(!battery.paused && battery.fps == 30 && battery.scale == 0.5, "battery wrong: \(battery)")
})

checks.append(Check(name: "PowerPolicy: hard pauses take priority") {
    let s = PowerSettings()
    try expect(PowerPolicy.directive(state: PowerState(screenLocked: true), occluded: false, settings: s).paused,
               "lock should pause")
    try expect(PowerPolicy.directive(state: PowerState(screensAsleep: true), occluded: false, settings: s).paused,
               "sleep should pause")
    try expect(PowerPolicy.directive(state: PowerState(lowPowerMode: true), occluded: false, settings: s).paused,
               "low power should pause")
    try expect(PowerPolicy.directive(state: PowerState(), occluded: true, settings: s).paused,
               "occlusion should pause")
    try expect(PowerPolicy.directive(
        state: PowerState(onBattery: true, batteryFraction: 0.1), occluded: false, settings: s).paused,
        "low battery should pause")
})

checks.append(Check(name: "PowerPolicy: respects disabled toggles") {
    var s = PowerSettings()
    s.pauseWhenOccluded = false
    try expect(!PowerPolicy.directive(state: PowerState(), occluded: true, settings: s).paused,
               "occlusion pause disabled but still paused")
    s.pauseOnLowPower = false
    try expect(!PowerPolicy.directive(state: PowerState(lowPowerMode: true), occluded: false, settings: s).paused,
               "low-power pause disabled but still paused")
})

// MARK: - Library persistence

checks.append(Check(name: "LibraryStore round-trips items, assignments, settings") {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("sd-selftest-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }

    let store = LibraryStore(rootURL: root)
    let item = try store.importShader(name: "Test", source: "void mainImage(){}", language: .shadertoy)
    store.assignments.mode = .independent
    store.assignments.perDisplay["display-1"] = item.id
    store.settings.targetFPS = 30

    let reloaded = LibraryStore(rootURL: root)
    try expect(reloaded.item(withID: item.id)?.name == "Test", "item lost")
    try expect(reloaded.item(withID: WallpaperItem.builtinAurora.id) != nil, "builtin missing")
    try expect(reloaded.assignments.mode == .independent, "mode lost")
    try expect(reloaded.assignments.perDisplay["display-1"] == item.id, "assignment lost")
    try expect(reloaded.settings.targetFPS == 30, "settings lost")
    let source = try String(contentsOf: reloaded.shaderSourceURL(for: item), encoding: .utf8)
    try expect(source == "void mainImage(){}", "shader source lost")

    reloaded.remove(item)
    try expect(reloaded.item(withID: item.id) == nil, "remove failed")
    try expect(reloaded.assignments.perDisplay.isEmpty, "dangling assignment after remove")
})

// MARK: - .shaderdesk documents

checks.append(Check(name: "ShaderDocument round-trips through a package") {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("sd-selftest-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let url = root.appendingPathComponent("Cosmic.shaderdesk")
    let source = "// @param k 0 1 0.5\nvoid mainImage(out vec4 c, in vec2 f){ c = vec4(k); }"
    try ShaderDocument.write(name: "Cosmic", source: source, language: .shadertoy,
                             thumbnailPNG: Data([0x89, 0x50]), to: url)

    let loaded = try ShaderDocument.read(from: url)
    try expect(loaded.name == "Cosmic", "name lost")
    try expect(loaded.source == source, "source lost")
    try expect(loaded.language == .shadertoy, "language lost")
    try expect(FileManager.default.fileExists(atPath: url.appendingPathComponent("thumbnail.png").path),
               "thumbnail missing")
})

// MARK: - Editor preview path (offscreen)

if let device = MTLCreateSystemDefaultDevice() {
    // Mirror the editor's compile path: parse @param pragmas, inject #defines,
    // translate, render offscreen. Non-black output + param sensitivity.
    let template = """
    // @param speed 0.0 4.0 1.0
    // @param zoom 0.5 8.0 3.0
    void mainImage(out vec4 fragColor, in vec2 fragCoord) {
        vec2 p = (fragCoord - 0.5 * iResolution.xy) / iResolution.y * zoom;
        float v = sin(p.x + iTime * speed) + sin(p.y);
        fragColor = vec4(0.5 + 0.5 * cos(v + vec3(0.0, 2.0, 4.0)), 1.0);
    }
    """

    func compileWithParams(zoom: Double) throws -> FragmentProgram {
        let defines = "#define speed (1.000000)\n#define zoom (\(String(format: "%.6f", zoom)))\n"
        let out = try ShaderToyTranslator.translate(defines + template)
        return FragmentProgram(librarySource: out.mslSource, functionName: out.functionName)
    }

    func meanLuma(_ image: OffscreenRenderer.Image) -> Double {
        var sum = 0.0
        for i in stride(from: 0, to: image.bgra.count, by: 4) {
            sum += Double(image.bgra[i]) + Double(image.bgra[i + 1]) + Double(image.bgra[i + 2])
        }
        return sum / Double(image.bgra.count / 4 * 3)
    }

    checks.append(Check(name: "editor preview: valid shader renders non-black") {
        let program = try compileWithParams(zoom: 3.0)
        let image = try OffscreenRenderer.render(program, width: 160, height: 100, time: 1.0, device: device)
        try expect(meanLuma(image) > 8, "output too dark: \(meanLuma(image))")
    })

    checks.append(Check(name: "editor preview: param slider changes output") {
        let a = try OffscreenRenderer.render(compileWithParams(zoom: 1.0), width: 160, height: 100, device: device)
        let b = try OffscreenRenderer.render(compileWithParams(zoom: 8.0), width: 160, height: 100, device: device)
        var diff = 0
        for i in 0..<a.bgra.count where abs(Int(a.bgra[i]) - Int(b.bgra[i])) > 12 { diff += 1 }
        try expect(diff > a.bgra.count / 20, "zoom change barely altered output (\(diff) px)")
    })

    checks.append(Check(name: "editor preview: time animates output") {
        let t0 = try OffscreenRenderer.render(compileWithParams(zoom: 3.0), width: 160, height: 100, time: 0, device: device)
        let t1 = try OffscreenRenderer.render(compileWithParams(zoom: 3.0), width: 160, height: 100, time: 1.5, device: device)
        var diff = 0
        for i in 0..<t0.bgra.count where abs(Int(t0.bgra[i]) - Int(t1.bgra[i])) > 12 { diff += 1 }
        try expect(diff > t0.bgra.count / 20, "time did not animate output (\(diff) px)")
    })
}

// MARK: - Playlists

checks.append(Check(name: "Playlist advance, wrap, resolve, persistence") {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("sd-selftest-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }

    let store = LibraryStore(rootURL: root)
    let a = try store.importShader(name: "A", source: "void mainImage(){}", language: .msl)
    let b = try store.importShader(name: "B", source: "void mainImage(){}", language: .msl)
    let playlist = Playlist(name: "P", itemIDs: [a.id, b.id], intervalMinutes: 5)
    store.addPlaylist(playlist)

    try expect(store.resolveWallpaper(playlist.id) == a.id, "should start at A")
    store.advancePlaylist(playlist.id)
    try expect(store.resolveWallpaper(playlist.id) == b.id, "should advance to B")
    store.advancePlaylist(playlist.id)
    try expect(store.resolveWallpaper(playlist.id) == a.id, "should wrap to A")
    // Direct item refs resolve to themselves.
    try expect(store.resolveWallpaper(a.id) == a.id, "item ref should pass through")

    // Position survives reload.
    store.advancePlaylist(playlist.id)
    let reloaded = LibraryStore(rootURL: root)
    try expect(reloaded.resolveWallpaper(playlist.id) == b.id, "position lost on reload")

    // Removing an item heals membership and state.
    reloaded.remove(b)
    try expect(reloaded.playlist(withID: playlist.id)?.itemIDs == [a.id], "membership not healed")
    try expect(reloaded.resolveWallpaper(playlist.id) == a.id, "state not healed")

    // Deleting an assigned playlist falls back to the built-in.
    reloaded.assignments.globalItem = playlist.id
    reloaded.removePlaylist(playlist.id)
    try expect(reloaded.assignments.globalItem == WallpaperItem.builtinAurora.id,
               "assignment not reset")
})

checks.append(Check(name: "Shuffled playlist covers all items each cycle") {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("sd-selftest-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }

    let store = LibraryStore(rootURL: root)
    var ids: [UUID] = []
    for i in 0..<5 {
        ids.append(try store.importShader(name: "S\(i)", source: "", language: .msl).id)
    }
    let playlist = Playlist(name: "P", itemIDs: ids, shuffle: true)
    store.addPlaylist(playlist)

    var seen = Set<UUID>()
    for _ in 0..<5 {
        if let current = store.resolveWallpaper(playlist.id) { seen.insert(current) }
        store.advancePlaylist(playlist.id)
    }
    try expect(seen == Set(ids), "cycle missed items: \(seen.count)/5")
})

// MARK: - Shader translation corpus

/// Translate + Metal-compile + build a render pipeline: the full path a pasted
/// ShaderToy shader takes to the desktop.
func buildPipeline(_ program: FragmentProgram, device: any MTLDevice) throws {
    let library = try MSLCompiler.makeLibrary(device: device, source: program.librarySource,
                                              userLineOffset: program.userLineOffset)
    guard let fragment = library.makeFunction(name: program.functionName) else {
        throw Failure(message: "missing fragment function \(program.functionName)")
    }
    let vertexLibrary = try device.makeLibrary(source: BuiltinShaders.mslHeader, options: nil)
    let descriptor = MTLRenderPipelineDescriptor()
    descriptor.vertexFunction = vertexLibrary.makeFunction(name: "sd_vertex_main")
    descriptor.fragmentFunction = fragment
    descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
    _ = try device.makeRenderPipelineState(descriptor: descriptor)
}

if let device = MTLCreateSystemDefaultDevice() {
    for entry in shaderToyCorpus {
        checks.append(Check(name: "corpus: \(entry.name)") {
            let out = try ShaderToyTranslator.translate(entry.glsl)
            try buildPipeline(FragmentProgram(librarySource: out.mslSource,
                                              functionName: out.functionName), device: device)
        })
    }

    checks.append(Check(name: "corpus: built-in MSL shaders still compile") {
        try buildPipeline(.default, device: device)
        try buildPipeline(.spanDiagnostic, device: device)
    })

    // Every builtin: params inject → compiles → renders non-black → animates.
    // Same path ProgramResolver takes (parse pragmas → #defines → compile).
    for item in WallpaperItem.builtins where item.source != "builtin:span-diagnostic" {
        checks.append(Check(name: "builtin \(item.name): compiles, renders, animates") {
            guard let source = BuiltinShaders.source(forBuiltin: item.source) else {
                throw Failure(message: "no source registered for \(item.source)")
            }
            let params = ShaderParam.parse(from: source)
            let program = FragmentProgram(msl: ShaderParam.defineBlock(params) + source)
            let a = try OffscreenRenderer.render(program, width: 256, height: 160, time: 1, device: device)
            let b = try OffscreenRenderer.render(program, width: 256, height: 160, time: 25, device: device)
            var lumaSum = 0.0
            var diff = 0
            for i in stride(from: 0, to: a.bgra.count, by: 4) {
                lumaSum += Double(a.bgra[i]) + Double(a.bgra[i+1]) + Double(a.bgra[i+2])
                if abs(Int(a.bgra[i]) - Int(b.bgra[i])) > 10 { diff += 1 }
            }
            let meanLuma = lumaSum / Double(a.bgra.count / 4 * 3)
            try expect(meanLuma > 4, "too dark: \(meanLuma)")
            try expect(meanLuma < 250, "blown out: \(meanLuma)")
            // >0.5% of pixels changed over 24s = animating.
            try expect(diff > a.bgra.count / 4 / 200, "does not animate (\(diff) px changed)")
        })
    }

    checks.append(Check(name: "diagnostics: error reports correct user line") {
        // Error is on line 3 of the user source ("vec3 c = ..." bad assignment).
        let bad = """
        void mainImage(out vec4 fragColor, in vec2 fragCoord) {
            vec2 uv = fragCoord / iResolution.xy;
            vec3 c = uv;
            fragColor = vec4(c, 1.0);
        }
        """
        do {
            _ = try ShaderToyTranslator.translate(bad)
            throw Failure(message: "expected translation to fail")
        } catch let error as ShaderCompileError {
            try expect(error.diagnostics.contains { $0.line == 3 && $0.severity == .error },
                       "no line-3 error in \(error.diagnostics)")
        }
    })

    checks.append(Check(name: "diagnostics: unsupported features rejected clearly") {
        do {
            _ = try ShaderToyTranslator.translate("vec2 mainSound(int samp, float time) { return vec2(0.0); }")
            throw Failure(message: "expected mainSound rejection")
        } catch let error as ShaderCompileError {
            try expect(error.log.contains("Audio shaders"), "wrong message: \(error.log)")
        }
        do {
            _ = try ShaderToyTranslator.translate("float x = 1.0;") // no mainImage
            throw Failure(message: "expected missing-mainImage rejection")
        } catch let error as ShaderCompileError {
            try expect(error.log.contains("mainImage"), "wrong message: \(error.log)")
        }
    })
} else {
    print("SKIP shader corpus (no Metal device)")
}

// MARK: - Runner

var failures = 0
for check in checks {
    do {
        try check.run()
        print("PASS \(check.name)")
    } catch {
        failures += 1
        print("FAIL \(check.name): \(error)")
    }
}
print("\(checks.count - failures)/\(checks.count) checks passed")
exit(failures == 0 ? 0 : 1)
