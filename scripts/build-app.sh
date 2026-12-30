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

# Generate Tadar macOS AppIcon.icns using Swift/AppKit.
ICONSET_DIR="$ROOT_DIR/dist/AppIcon.iconset"
rm -rf "$ICONSET_DIR"
mkdir -p "$ICONSET_DIR"
swift - "$ICONSET_DIR" <<'SWIFT'
import AppKit
import Foundation

let outDir = CommandLine.arguments[1]
let sizes: [(Int, String)] = [
    (16, "icon_16x16.png"), (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"), (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"), (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"), (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"), (1024, "icon_512x512@2x.png")
]

for (px, filename) in sizes {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let rect = NSRect(x: 0, y: 0, width: px, height: px)
    let pad = CGFloat(px) * 0.08
    let bgRect = rect.insetBy(dx: pad, dy: pad)
    let bgPath = NSBezierPath(roundedRect: bgRect, xRadius: CGFloat(px) * 0.22, yRadius: CGFloat(px) * 0.22)
    NSColor(calibratedRed: 27/255, green: 36/255, blue: 51/255, alpha: 1).setFill()
    bgPath.fill()

    // Concentric Tadar blue circles
    let center = NSPoint(x: CGFloat(px) / 2, y: CGFloat(px) / 2)
    let rOuter = CGFloat(px) * 0.30
    let rMid = CGFloat(px) * 0.20
    let rInner = CGFloat(px) * 0.105

    NSColor(calibratedRed: 220/255, green: 235/255, blue: 255/255, alpha: 0.28).setFill()
    NSBezierPath(ovalIn: NSRect(x: center.x - rOuter, y: center.y - rOuter, width: rOuter * 2, height: rOuter * 2)).fill()

    NSColor(calibratedRed: 128/255, green: 181/255, blue: 255/255, alpha: 0.55).setFill()
    NSBezierPath(ovalIn: NSRect(x: center.x - rMid, y: center.y - rMid, width: rMid * 2, height: rMid * 2)).fill()

    NSColor(calibratedRed: 43/255, green: 127/255, blue: 255/255, alpha: 1.0).setFill()
    NSBezierPath(ovalIn: NSRect(x: center.x - rInner, y: center.y - rInner, width: rInner * 2, height: rInner * 2)).fill()

    NSGraphicsContext.restoreGraphicsState()
    let data = rep.representation(using: .png, properties: [:])!
    try data.write(to: URL(fileURLWithPath: "\(outDir)/\(filename)"))
}
SWIFT

if command -v iconutil >/dev/null 2>&1; then
  iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns" || true
fi
rm -rf "$ICONSET_DIR"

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
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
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
