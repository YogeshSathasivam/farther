#!/bin/sh
# Exports the game and makes the files people download:
#   dist/Farther-<version>-windows-x64.zip
#   dist/Farther-<version>-windows-x64-setup.exe   (needs makensis)
#   dist/Farther-<version>-macos-universal.dmg         (on a Mac)
# Usage: tools/package.sh [windows|macos|all]
# The native libraries must be built first: tools/build_native.sh macos, tools/build_native.sh windows.
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
GODOT="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
WHAT="${1:-all}"
VERSION="$(sed -n 's/^config\/version="\(.*\)"/\1/p' project.godot)"
mkdir -p dist build
# Keep Godot from scanning packaged output as if it were part of the project.
touch dist/.gdignore build/.gdignore
"$GODOT" --headless --path . --import > /dev/null 2>&1 || true

if [ "$WHAT" = "windows" ] || [ "$WHAT" = "all" ]; then
	[ -f bin/libfarther_native.windows.template_release.x86_64.dll ] || { echo "Build the Windows library first: tools/build_native.sh windows"; exit 1; }
	STAGE="build/windows-package/Farther"
	rm -rf build/windows build/windows-package
	mkdir -p build/windows "$STAGE"
	"$GODOT" --headless --path . --export-release "Windows" build/windows/Farther.exe 2>&1 | grep -E "ERROR|WARNING" || true
	[ -f build/windows/Farther.exe ] || { echo "Windows export failed"; exit 1; }
	cp build/windows/Farther.exe build/windows/Farther.pck build/windows/*.dll "$STAGE/"
	# Windows line endings so Notepad shows them properly.
	for f in tools/packaging/READ-ME-FIRST.txt LICENSE THIRD-PARTY-NOTICES.md assets/ui/fonts/inter_LICENSE.txt; do
		name="$(basename "$f")"; case "$name" in LICENSE) name="LICENSE.txt";; THIRD-PARTY-NOTICES.md) name="THIRD-PARTY-NOTICES.txt";; esac
		sed 's/$/\r/' "$f" > "$STAGE/$name"
	done
	rm -f "dist/Farther-$VERSION-windows-x64.zip"
	(cd build/windows-package && zip -q -r -9 "$ROOT/dist/Farther-$VERSION-windows-x64.zip" Farther)
	echo "made dist/Farther-$VERSION-windows-x64.zip"
	if command -v makensis > /dev/null 2>&1; then
		# makensis needs a UTF-8 locale to build a Unicode installer; without one it aborts.
		LC_ALL="${LC_ALL:-en_US.UTF-8}" LANG="${LANG:-en_US.UTF-8}" makensis -V2 -DVERSION="$VERSION" -DSRC="$ROOT/$STAGE" -DICON="$ROOT/icon.ico" -DOUT="$ROOT/dist/Farther-$VERSION-windows-x64-setup.exe" tools/packaging/installer.nsi
		echo "made dist/Farther-$VERSION-windows-x64-setup.exe"
	else
		echo "makensis not found: skipped the Windows installer"
	fi
fi

if [ "$WHAT" = "macos" ] || [ "$WHAT" = "all" ]; then
	[ "$(uname)" = "Darwin" ] || { echo "The Mac package can only be made on a Mac"; exit 1; }
	[ -f bin/libfarther_native.macos.template_release.dylib ] || { echo "Build the Mac library first: tools/build_native.sh macos"; exit 1; }
	rm -rf build/macos build/macos-package
	mkdir -p build/macos build/macos-package
	"$GODOT" --headless --path . --export-release "macOS" build/macos/Farther.app 2>&1 | grep -E "ERROR|WARNING" || true
	[ -d build/macos/Farther.app ] || { echo "Mac export failed"; exit 1; }
	cp -R build/macos/Farther.app build/macos-package/
	cp tools/packaging/READ-ME-FIRST.txt build/macos-package/"Read me first.txt"
	# The licences ask for their texts to come with every copy.
	mkdir build/macos-package/Licences
	cp LICENSE build/macos-package/Licences/LICENSE.txt
	cp THIRD-PARTY-NOTICES.md build/macos-package/Licences/THIRD-PARTY-NOTICES.txt
	cp assets/ui/fonts/inter_LICENSE.txt build/macos-package/Licences/
	ln -s /Applications build/macos-package/Applications
	rm -f "dist/Farther-$VERSION-macos-universal.dmg"
	hdiutil create -quiet -volname "Farther" -srcfolder build/macos-package -fs HFS+ -format UDZO -imagekey zlib-level=9 "dist/Farther-$VERSION-macos-universal.dmg"
	rm -rf build/macos-package
	echo "made dist/Farther-$VERSION-macos-universal.dmg"
fi
(cd dist && shasum -a 256 Farther-"$VERSION"-*.* > "SHA256SUMS-$VERSION.txt" && cat "SHA256SUMS-$VERSION.txt")
