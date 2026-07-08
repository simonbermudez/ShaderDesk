// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "ShaderDesk",
    platforms: [.macOS(.v14)],
    targets: [
        // Models, persistence, display identity, power policy. No AppKit-window dependencies.
        .target(name: "SDCore"),
        // Renderers, uniform contract, render clock. Renderers attach to a host NSView —
        // they never create or own windows (the screensaver target reuses them as-is).
        .target(name: "SDEngine", dependencies: ["SDCore"]),
        // The app: desktop windows, engine controller, UI.
        .executableTarget(
            name: "ShaderDesk",
            dependencies: ["SDCore", "SDEngine"],
            path: "Sources/ShaderDeskApp"
        ),
        // CLT-only dev machines have no XCTest; `swift run sd-selftest` is the test suite.
        .executableTarget(name: "sd-selftest", dependencies: ["SDCore"], path: "Sources/SDSelfTest"),
    ]
)
