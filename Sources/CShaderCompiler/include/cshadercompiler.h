#pragma once

// Umbrella header exposing the glslang and SPIRV-Cross C APIs to Swift.
// Headers live in Vendor/prebuilt (built by Vendor/build-shader-tools.sh);
// relative includes avoid depending on -I flag working directories.

#include "../../../Vendor/prebuilt/include/glslang/Include/glslang_c_interface.h"
#include "../../../Vendor/prebuilt/include/glslang/Public/resource_limits_c.h"
#include "../../../Vendor/prebuilt/include/spirv_cross/spirv_cross_c.h"
