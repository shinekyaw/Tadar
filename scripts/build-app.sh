#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Tadar"
BUNDLE_DIR="$ROOT_DIR/dist/${APP_NAME}.app"
CONTENTS_DIR="$BUNDLE_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
HELPERS_DIR="$CONTENTS_DIR/Helpers"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

echo "==> 1/4 Building Go Outline SDK bridge (outline-bridge)..."
mkdir -p "$ROOT_DIR/bridge/bin"
(
  cd "$ROOT_DIR/bridge"
  CGO_ENABLED=1 go build -ldflags='-s -w' -o bin/outline-bridge ./cmd/outline-bridge
)

echo "==> 2/4 Building native SwiftUI app (OutlineCraft)..."
(
  cd "$ROOT_DIR"
  swift build -c release
)

echo "==> 3/4 Assembling macOS .app bundle..."
rm -rf "$BUNDLE_DIR"
mkdir -p "$MACOS_DIR" "$HELPERS_DIR" "$RESOURCES_DIR"

cp "$ROOT_DIR/.build/release/OutlineCraft" "$MACOS_DIR/OutlineCraft"
cp "$ROOT_DIR/bridge/bin/outline-bridge" "$HELPERS_DIR/outline-bridge"
chmod +x "$MACOS_DIR/OutlineCraft" "$HELPERS_DIR/outline-bridge"

# App icon (source: design/logo-kit/icons/app-icon-macos.svg).
cp "$ROOT_DIR/assets/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"

cat > "$CONTENTS_DIR/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>Tadar</string>
    <key>CFBundleExecutable</key>
    <string>OutlineCraft</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>org.tadar.macos</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Tadar</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.2.0</string>
    <key>CFBundleVersion</key>
    <string>2</string>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleURLName</key>
            <string>Outline Access Key</string>
            <key>CFBundleURLSchemes</key>
            <array>
                <string>ss</string>
                <string>ssconf</string>
            </array>
        </dict>
    </array>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
PLIST

echo "==> 4/4 Code signing for local macOS execution..."
SIGN_IDENTITY="${SIGN_IDENTITY:-}"
if [ -z "$SIGN_IDENTITY" ]; then
  if security find-identity -p codesigning "$HOME/Library/Keychains/login.keychain-db" 2>/dev/null | grep -q '"Tadar Local"'; then
    SIGN_IDENTITY="Tadar Local"
  elif security find-identity -p codesigning "$HOME/Library/Keychains/login.keychain-db" 2>/dev/null | grep -q '"Outline Craft Local"'; then
    SIGN_IDENTITY="Outline Craft Local"
  else
    SIGN_IDENTITY="-"
  fi
fi

echo "    Using signing identity: $SIGN_IDENTITY"
codesign --force --sign "$SIGN_IDENTITY" "$HELPERS_DIR/outline-bridge"
codesign --force --deep --sign "$SIGN_IDENTITY" "$BUNDLE_DIR"

echo "Built: $BUNDLE_DIR"
