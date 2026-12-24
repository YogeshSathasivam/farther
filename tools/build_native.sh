#!/bin/sh
# Builds SDL and the game's native library.
# Usage: tools/build_native.sh macos|windows
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PLATFORM="${1:-macos}"
[ -f "$ROOT/native/thirdparty/build/sdl-$PLATFORM/libSDL3.a" ] || "$ROOT/tools/build_sdl.sh" "$PLATFORM"
cd "$ROOT/native"
if [ "$PLATFORM" = "windows" ]; then
	scons platform=windows arch=x86_64 use_mingw=yes target=template_release -j8
else
	scons platform=macos arch=arm64 target=template_release -j8
fi
