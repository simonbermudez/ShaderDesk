#!/bin/bash
# Build glslang + SPIRV-Cross as universal (arm64 + x86_64) static libraries.
#
# One-shot: outputs are committed under Vendor/prebuilt/ so day-to-day builds
# never need cmake. Re-run only to upgrade the pinned tags below (then run the
# sd-selftest shader corpus to catch translator regressions).
set -euo pipefail
cd "$(dirname "$0")"

GLSLANG_TAG="16.3.0"
SPIRV_CROSS_TAG="vulkan-sdk-1.4.350.1"
DEPLOYMENT_TARGET="14.0"
ARCHS="arm64;x86_64"

WORK="$PWD/.work"
PREBUILT="$PWD/prebuilt"
mkdir -p "$WORK"
rm -rf "$PREBUILT"
mkdir -p "$PREBUILT/lib" "$PREBUILT/include"

CMAKE_COMMON=(
    -DCMAKE_BUILD_TYPE=Release
    -DCMAKE_OSX_ARCHITECTURES="$ARCHS"
    -DCMAKE_OSX_DEPLOYMENT_TARGET="$DEPLOYMENT_TARGET"
    -DBUILD_SHARED_LIBS=OFF
    -DCMAKE_POSITION_INDEPENDENT_CODE=ON
)

# ---- glslang (C API, no SPIRV-Tools optimizer, no binaries/tests) ----
if [ ! -d "$WORK/glslang" ]; then
    git clone --depth 1 --branch "$GLSLANG_TAG" https://github.com/KhronosGroup/glslang "$WORK/glslang"
fi
cmake -S "$WORK/glslang" -B "$WORK/glslang/build" "${CMAKE_COMMON[@]}" \
    -DENABLE_OPT=OFF \
    -DENABLE_GLSLANG_BINARIES=OFF \
    -DGLSLANG_TESTS=OFF \
    -DENABLE_HLSL=OFF
cmake --build "$WORK/glslang/build" -j"$(sysctl -n hw.ncpu)"

find "$WORK/glslang/build" -name '*.a' -exec cp {} "$PREBUILT/lib/" \;
mkdir -p "$PREBUILT/include/glslang/Include" "$PREBUILT/include/glslang/Public"
cp "$WORK/glslang/glslang/Include/glslang_c_interface.h" "$PREBUILT/include/glslang/Include/"
cp "$WORK/glslang/glslang/Include/glslang_c_shader_types.h" "$PREBUILT/include/glslang/Include/"
cp "$WORK/glslang/glslang/Include/visibility.h" "$PREBUILT/include/glslang/Include/" 2>/dev/null || true
cp "$WORK/glslang/glslang/Public/resource_limits_c.h" "$PREBUILT/include/glslang/Public/"

# ---- SPIRV-Cross (C API, MSL backend, static) ----
if [ ! -d "$WORK/SPIRV-Cross" ]; then
    git clone --depth 1 --branch "$SPIRV_CROSS_TAG" https://github.com/KhronosGroup/SPIRV-Cross "$WORK/SPIRV-Cross"
fi
cmake -S "$WORK/SPIRV-Cross" -B "$WORK/SPIRV-Cross/build" "${CMAKE_COMMON[@]}" \
    -DSPIRV_CROSS_STATIC=ON \
    -DSPIRV_CROSS_SHARED=OFF \
    -DSPIRV_CROSS_CLI=OFF \
    -DSPIRV_CROSS_ENABLE_TESTS=OFF
cmake --build "$WORK/SPIRV-Cross/build" -j"$(sysctl -n hw.ncpu)"

find "$WORK/SPIRV-Cross/build" -name '*.a' -exec cp {} "$PREBUILT/lib/" \;
mkdir -p "$PREBUILT/include/spirv_cross"
cp "$WORK/SPIRV-Cross/spirv_cross_c.h" "$WORK/SPIRV-Cross/spirv.h" "$PREBUILT/include/spirv_cross/"

echo
echo "Built libraries:"
lipo -archs "$PREBUILT/lib/libglslang.a" | sed 's/^/  libglslang.a: /'
lipo -archs "$PREBUILT/lib/libspirv-cross-c.a" | sed 's/^/  libspirv-cross-c.a: /'
ls "$PREBUILT/lib"
