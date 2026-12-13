#!/bin/bash
# Builds Riptide.app into ./build.
#
#   Scripts/build-app.sh             development build for this Mac, signed with your
#                                    Apple Development certificate when you have one
#   Scripts/build-app.sh --install   also copies it to /Applications
#
# Scripts/release.sh drives this with the variables below for a distributable build:
#   RIPTIDE_UNIVERSAL=1        build for Apple silicon and Intel
#   RIPTIDE_SIGN_IDENTITY=…    codesigning identity (default: first Apple Development one)
#   RIPTIDE_VERSION / RIPTIDE_BUILD   marketing version and build number (default: from git)
set -euo pipefail
cd "$(dirname "$0")/.."

ARCH_FLAGS=()
[ "${RIPTIDE_UNIVERSAL:-0}" = "1" ] && ARCH_FLAGS=(--arch arm64 --arch x86_64)
swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --product Riptide
swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --product riptidectl
PRODUCTS=$(swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --show-bin-path)

# Version: the latest vX.Y.Z tag, and the commit count as an always-increasing build number.
if git rev-parse --git-dir >/dev/null 2>&1 && git rev-parse HEAD >/dev/null 2>&1; then
    GIT_VERSION=$(git describe --tags --abbrev=0 --match 'v[0-9]*' 2>/dev/null | sed 's/^v//' || true)
    GIT_BUILD=$(git rev-list --count HEAD)
fi
VERSION="${RIPTIDE_VERSION:-${GIT_VERSION:-0.0.0}}"
BUILD="${RIPTIDE_BUILD:-${GIT_BUILD:-0}}"

APP=build/Riptide.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$PRODUCTS/Riptide" "$APP/Contents/MacOS/Riptide"
cp "$PRODUCTS/riptidectl" "$APP/Contents/MacOS/riptidectl"
ditto "$PRODUCTS/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
# SwiftPM links frameworks relative to the build folder; inside the app they live in Frameworks.
if ! otool -l "$APP/Contents/MacOS/Riptide" | grep -q "@executable_path/../Frameworks"; then
    install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP/Contents/MacOS/Riptide"
fi

cp Resources/Info.plist "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD" "$APP/Contents/Info.plist"

if [ ! -f build/AppIcon.icns ] || [ Scripts/make-icon.swift -nt build/AppIcon.icns ]; then
    rm -rf build/AppIcon.iconset
    swift Scripts/make-icon.swift build/AppIcon.iconset
    iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# A stable signing identity keeps the Accessibility grant across rebuilds;
# ad-hoc signatures change with every build and macOS forgets the approval.
IDENTITY="${RIPTIDE_SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/ {print $2; exit}')}"
if [ -n "$IDENTITY" ]; then
    SIGN=(codesign --force --options runtime --timestamp --sign "$IDENTITY")
    case "$IDENTITY" in Developer\ ID*) ;; *) SIGN=(codesign --force --options runtime --sign "$IDENTITY") ;; esac
else
    SIGN=(codesign --force --sign -)
fi

# Sign inside-out: Sparkle's helpers, the framework, the CLI, then the app.
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
"${SIGN[@]}" "$SPARKLE/XPCServices/Installer.xpc"
"${SIGN[@]}" --preserve-metadata=entitlements "$SPARKLE/XPCServices/Downloader.xpc"
"${SIGN[@]}" "$SPARKLE/Autoupdate"
"${SIGN[@]}" "$SPARKLE/Updater.app"
"${SIGN[@]}" "$APP/Contents/Frameworks/Sparkle.framework"
"${SIGN[@]}" "$APP/Contents/MacOS/riptidectl"
"${SIGN[@]}" "$APP"
codesign --verify --deep --strict "$APP"
echo "Riptide $VERSION ($BUILD), signed by: ${IDENTITY:-ad hoc}"

if [ "${1:-}" = "--install" ]; then
    rm -rf /Applications/Riptide.app
    ditto "$APP" /Applications/Riptide.app
    echo "Installed to /Applications/Riptide.app"
else
    echo "Built $APP"
fi
