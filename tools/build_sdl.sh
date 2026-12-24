#!/bin/sh
# Builds SDL as a small static library for the wheel and force feedback code.
# Usage: tools/build_sdl.sh macos|windows
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SDL="$ROOT/native/thirdparty/SDL"
PLATFORM="${1:-macos}"
OUT="$ROOT/native/thirdparty/build/sdl-$PLATFORM"
COMMON="-DCMAKE_BUILD_TYPE=Release -DSDL_SHARED=OFF -DSDL_STATIC=ON -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
 -DSDL_VIDEO=OFF -DSDL_AUDIO=OFF -DSDL_RENDER=OFF -DSDL_GPU=OFF -DSDL_CAMERA=OFF -DSDL_SENSOR=OFF \
 -DSDL_POWER=OFF -DSDL_DIALOG=OFF -DSDL_TRAY=OFF -DSDL_TEST_LIBRARY=OFF -DSDL_TESTS=OFF -DSDL_EXAMPLES=OFF \
 -DSDL_JOYSTICK=ON -DSDL_HAPTIC=ON -DSDL_HIDAPI=ON -DSDL_HIDAPI_LIBUSB=OFF -DSDL_INSTALL=OFF"
# Godot carries its own copy of SDL. Rename our Objective-C classes so the two never clash.
RENAME="-DSDL3_RumbleMotor=FartherSDL_RumbleMotor -DSDL3_RumbleContext=FartherSDL_RumbleContext"
if [ "$PLATFORM" = "windows" ]; then
	cmake -S "$SDL" -B "$OUT" $COMMON -DCMAKE_TOOLCHAIN_FILE="$SDL/build-scripts/cmake-toolchain-mingw64-x86_64.cmake"
else
	cmake -S "$SDL" -B "$OUT" $COMMON "-DCMAKE_OSX_ARCHITECTURES=arm64;x86_64" -DCMAKE_OSX_DEPLOYMENT_TARGET=13.0 \
		"-DCMAKE_C_FLAGS=$RENAME" "-DCMAKE_OBJC_FLAGS=$RENAME"
fi
cmake --build "$OUT" -j 8
ls -la "$OUT"/libSDL3.a
