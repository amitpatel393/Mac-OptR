#!/bin/sh
# Builds build/OptR.app (a universal binary for Apple silicon and Intel).
# Usage: ./build.sh
set -e
cd "$(dirname "$0")"

VERSION="${VERSION:-1.1.1}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
BUNDLE_ID="io.github.amitpatel393.OptR"

ARCHS="--arch arm64 --arch x86_64"
swift build -c release $ARCHS
BIN="$(swift build -c release $ARCHS --show-bin-path)/OptR"

APP="build/OptR.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/OptR"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>OptR</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundleName</key><string>OptR</string>
    <key>CFBundleDisplayName</key><string>OptR</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSHumanReadableCopyright</key><string>MIT License</string>
</dict>
</plist>
EOF

# SIGN_IDENTITY names a code-signing certificate. Signing every build with
# the same one lets macOS keep the Accessibility permission across updates;
# without it the build is signed ad hoc, which is enough to run locally.
# Only a Developer ID signature and notarization (paid Apple Developer
# Program) avoid the Gatekeeper warning on other Macs.
codesign --force --sign "${SIGN_IDENTITY:--}" "$APP"
echo "Built $APP ($VERSION)"
