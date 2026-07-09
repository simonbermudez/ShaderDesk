# ShaderDesk

The ultimate native macOS wallpaper app — animated Metal-shader wallpapers,
video, images, and web pages across every display, with a built-in shader
editor and a screensaver. Built for macOS 26 (min macOS 15), universal
(Apple Silicon + Intel), distributed direct (Developer ID, notarized).

## Features

- **Content types**: Metal shader wallpapers (headline), 4K video, static
  images, and web pages.
- **Multi-monitor**: Cloned (same, phase-locked), Independent (per display),
  and **Spanned** (one wallpaper seamless across all displays).
- **Shader authoring, two languages**:
  - Paste **ShaderToy GLSL** (`mainImage`, `iTime`, `iResolution`, `iChannel0-3`…),
    translated to Metal at runtime via glslang → SPIR-V → SPIRV-Cross.
  - Write **native Metal (MSL)** against the `SDUniforms` contract.
  - Shaders are *responsive*: `sd_canvas_coord` makes one shader adapt to any
    resolution and span monitors seamlessly.
  - Live editor: code + preview + `// @param name min max default` sliders +
    diagnostics that point at the right source line. Export as `.shaderdesk`.
- **Playlists**: auto-advance by interval / daily / on wake, shuffle, per-display
  or global, position survives relaunch.
- **Power-aware** (Wallper parity): pause when a fullscreen app covers a display,
  throttle FPS / halve resolution on battery, pause in Low Power Mode / low
  battery / on lock / display sleep. Per-display; one covered display never
  freezes the others.
- **Screensaver**: reliable in-app idle screensaver (recommended on modern
  macOS), plus a classic `.saver` bundle whose content the app mirrors into the
  legacyScreenSaver sandbox container.

## Architecture

Local SwiftPM package. Renderers attach to a host `NSView` — they never own
windows — so the app and the screensaver share one engine.

| Module | Responsibility |
|---|---|
| `SDCore` | Models, JSON persistence, display identity, canvas math, power policy |
| `SDEngine` | Renderers (shader/video/image/web), uniform contract, render clock, offscreen render |
| `SDShaderCompiler` | ShaderToy GLSL → MSL translation + runtime MSL compile + diagnostics |
| `CShaderCompiler` | C shim over glslang + SPIRV-Cross (prebuilt universal static libs in `Vendor/`) |
| `ShaderDesk` (app) | Desktop windows, engine controller, monitors, SwiftUI UI, editor |
| `ShaderDeskSaver` | `.saver` bundle reusing the engine (`Scripts/build-saver.sh`) |

## Build & run

```sh
Scripts/build-app.sh debug --run     # assemble ShaderDesk.app and launch
swift run sd-selftest                # test suite (CLT has no XCTest)
Scripts/build-saver.sh               # build the .saver bundle
Scripts/release.sh                   # signed release app + DMG
Scripts/notarize.sh build/ShaderDesk-0.1.0.dmg   # needs Developer ID
```

Rebuild the shader toolchain (only to bump pinned tags):
`Vendor/build-shader-tools.sh` (needs `cmake`; outputs are committed).

## Status

Phases 1–10 complete: shader engine, multi-monitor spanning, GLSL→MSL, library +
playlists, editor, video/image/web renderers, power management, screensaver, and
signed packaging. A universal (arm64+x86_64) binary requires a full Xcode
toolchain; Command Line Tools produce a host-arch build.
