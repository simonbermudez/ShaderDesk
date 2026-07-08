// ShaderDesk self-test runner.
//
// Xcode (and therefore XCTest/swift-testing) is not required on dev machines —
// only the Command Line Tools. This executable fills the gap: `swift run
// sd-selftest` runs every registered check and exits non-zero on failure.
// Later phases register shader-corpus and policy checks here.

import Foundation
import SDCore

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
