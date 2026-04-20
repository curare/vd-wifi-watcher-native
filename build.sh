#!/bin/bash
#
# build.sh - Build vd-wifi-watcher-native as a proper macOS app bundle
#

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_NAME="vd-wifi-watcher-native"
APP_NAME="vd-wifi-watcher-native"
BUILD_DIR="$SCRIPT_DIR/.build/release"
APP_BUNDLE="$BUILD_DIR/${APP_NAME}.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
HELPERS_DIR="$CONTENTS_DIR/Helpers"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

echo "Building $PROJECT_NAME..."
echo ""

# Build both targets
echo "Building executables..."
swift build -c release 2>&1 | grep -E "(error|warning|Linking|Build)" || true

# Check if main executable exists
if [ ! -f "$BUILD_DIR/$APP_NAME" ]; then
    echo "ERROR: Main executable not found at $BUILD_DIR/$APP_NAME"
    exit 1
fi

if [ ! -f "$BUILD_DIR/${APP_NAME}-watcher" ]; then
    echo "ERROR: Watcher executable not found at $BUILD_DIR/${APP_NAME}-watcher"
    exit 1
fi

echo ""
echo "Creating app bundle structure..."

# Remove existing bundle if present
rm -rf "$APP_BUNDLE"

# Create directories
mkdir -p "$MACOS_DIR"
mkdir -p "$HELPERS_DIR"
mkdir -p "$RESOURCES_DIR"

# Copy main executable to MacOS directory
cp "$BUILD_DIR/$APP_NAME" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"

# Copy watcher to Helpers directory
cp "$BUILD_DIR/${APP_NAME}-watcher" "$HELPERS_DIR/${APP_NAME}-watcher"
chmod +x "$HELPERS_DIR/${APP_NAME}-watcher"

# Create Info.plist
cat > "$CONTENTS_DIR/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>vd-wifi-watcher-native</string>
    <key>CFBundleIdentifier</key>
    <string>com.local.vd-wifi-watcher-native</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>vd-wifi-watcher</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSHumanReadableCopyright</key>
    <string>Copyright © 2026. MIT License.</string>
    <key>NSMainStoryboardFile</key>
    <string></string>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
EOF

# Create PkgInfo
echo -n "APPL????" > "$CONTENTS_DIR/PkgInfo"

echo "✓ App bundle created at: $APP_BUNDLE"
echo ""
echo "To install:"
echo "  1. Open Finder and go to Applications"
echo "  2. Copy $APP_BUNDLE to /Applications/"
echo "  3. Double-click /Applications/${APP_NAME}.app"
echo ""
echo "To create distribution zip:"
echo "  cd \"$BUILD_DIR\""
echo "  zip -r \"${APP_NAME}.zip\" \"${APP_NAME}.app\""
