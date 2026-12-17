#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
BUILD="$PWD/.build"
APP="$BUILD/ScrollSnap.app"
export COPYFILE_DISABLE=1
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$BUILD/AppIcon.iconset"
cp Info.plist "$APP/Contents/"
cp LICENSE "$APP/Contents/Resources/LICENSE"
plutil -lint "$APP/Contents/Info.plist"
swift -module-cache-path "$BUILD/cache" Icon.swift "$BUILD/AppIcon.iconset" "$APP/Contents/Resources/AppIcon.icns"

# Build only the current architecture for development, or both for distribution.
compile() {
    swiftc -swift-version 5 -target "$1-apple-macos14.0" -O -whole-module-optimization \
        -file-prefix-map "$PWD=." -debug-prefix-map "$PWD=." \
        -module-cache-path "$BUILD/cache" Sources/*.swift -o "$BUILD/ScrollSnap-$1"
}
case "${1:-}" in
    --universal)
        compile arm64
        compile x86_64
        lipo -create "$BUILD/ScrollSnap-arm64" "$BUILD/ScrollSnap-x86_64" -output "$APP/Contents/MacOS/ScrollSnap"
        ;;
    "")
        arch="$(uname -m)"
        compile "$arch"
        cp "$BUILD/ScrollSnap-$arch" "$APP/Contents/MacOS/ScrollSnap"
        ;;
    *) echo "Usage: ./build.sh [--universal]" >&2; exit 2 ;;
esac
codesign --force --sign "${SCROLLSNAP_SIGN_IDENTITY:--}" --timestamp=none "$APP"
codesign --verify --strict --all-architectures --verbose=2 "$APP"
echo "$APP"
