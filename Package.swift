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
        // C shim over the glslang + SPIRV-Cross C APIs (prebuilt universal static
        // libs in Vendor/prebuilt, produced by Vendor/build-shader-tools.sh).
        .target(
            name: "CShaderCompiler",
            linkerSettings: [
                .unsafeFlags(["-LVendor/prebuilt/lib"]),
                .linkedLibrary("glslang"),
                .linkedLibrary("glslang-default-resource-limits"),
                .linkedLibrary("SPIRV"),
                .linkedLibrary("OSDependent"),
                .linkedLibrary("spirv-cross-c"),
                .linkedLibrary("spirv-cross-msl"),
                .linkedLibrary("spirv-cross-glsl"),
                .linkedLibrary("spirv-cross-cpp"),
                .linkedLibrary("spirv-cross-hlsl"),
                .linkedLibrary("spirv-cross-reflect"),
                .linkedLibrary("spirv-cross-util"),
                .linkedLibrary("spirv-cross-core"),
                .linkedLibrary("c++"),
            ]
        ),
        // ShaderToy-GLSL → SPIR-V → MSL translation + runtime MSL compilation.
        .target(name: "SDShaderCompiler", dependencies: ["CShaderCompiler"]),
        // The app: desktop windows, engine controller, UI.
        .executableTarget(
            name: "ShaderDesk",
            dependencies: ["SDCore", "SDEngine", "SDShaderCompiler"],
            path: "Sources/ShaderDeskApp"
        ),
        // CLT-only dev machines have no XCTest; `swift run sd-selftest` is the test suite.
        .executableTarget(
            name: "sd-selftest",
            dependencies: ["SDCore", "SDEngine", "SDShaderCompiler"],
            path: "Sources/SDSelfTest"
        ),
    ]
)
