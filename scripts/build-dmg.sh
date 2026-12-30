#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Tadar"
BUNDLE_DIR="$ROOT_DIR/dist/${APP_NAME}.app"
REBUILD=0

for arg in "$@"; do
  case "$arg" in
    --rebuild)
      REBUILD=1
      ;;
    -h|--help)
      cat <<'USAGE'
Usage: ./scripts/build-dmg.sh [--rebuild]

Creates a distributable macOS .dmg installer from dist/Tadar.app.

Environment variables (optional, for Developer ID distribution):
  SIGN_IDENTITY   Code signing identity (e.g. "Developer ID Application: Name (TEAMID)")
  NOTARY_PROFILE  notarytool keychain profile name for notarization & stapling
USAGE
      exit 0
      ;;
    *)
      echo "Unknown option: $arg" >&2
      exit 1
      ;;
  esac
done

if [ "$REBUILD" -eq 1 ] || [ ! -d "$BUNDLE_DIR" ]; then
  echo "==> Building ${APP_NAME}.app..."
  "$ROOT_DIR/scripts/build-app.sh"
fi

if [ ! -d "$BUNDLE_DIR" ]; then
  echo "Error: App bundle not found at $BUNDLE_DIR" >&2
  exit 1
fi

INFO_PLIST="$BUNDLE_DIR/Contents/Info.plist"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$INFO_PLIST" 2>/dev/null || echo "1.0.0")"
ARCH="$(lipo -archs "$BUNDLE_DIR/Contents/MacOS/OutlineCraft" 2>/dev/null | tr ' ' '-' || uname -m)"
DMG_NAME="Tadar-${VERSION}-${ARCH}.dmg"
DMG_PATH="$ROOT_DIR/dist/${DMG_NAME}"

SIGN_IDENTITY="${SIGN_IDENTITY:-}"
NOTARY_PROFILE="${NOTARY_PROFILE:-}"

if [ -n "$SIGN_IDENTITY" ] && [ "$SIGN_IDENTITY" != "-" ]; then
  echo "==> Signing app bundle with Developer ID: $SIGN_IDENTITY"
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$BUNDLE_DIR/Contents/Helpers/outline-bridge"
  codesign --force --options runtime --timestamp --deep --sign "$SIGN_IDENTITY" "$BUNDLE_DIR"
fi

STAGE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/tadar-dmg.XXXXXX")"
trap 'rm -rf "$STAGE_DIR"' EXIT

echo "==> Staging ${APP_NAME}.app and /Applications link..."
ditto "$BUNDLE_DIR" "$STAGE_DIR/${APP_NAME}.app"
ln -s /Applications "$STAGE_DIR/Applications"

echo "==> Creating DMG: $DMG_PATH"
rm -f "$DMG_PATH"
hdiutil create \
  -volname "$APP_NAME" \
  -srcfolder "$STAGE_DIR" \
  -ov \
  -format UDZO \
  -imagekey zlib-level=9 \
  "$DMG_PATH"

if [ -n "$SIGN_IDENTITY" ] && [ "$SIGN_IDENTITY" != "-" ]; then
  echo "==> Signing DMG..."
  codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG_PATH"
fi

if [ -n "$NOTARY_PROFILE" ]; then
  echo "==> Submitting DMG for notarization (profile: $NOTARY_PROFILE)..."
  xcrun notarytool submit "$DMG_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
  echo "==> Stapling notarization ticket..."
  xcrun stapler staple "$DMG_PATH"
fi

echo "==> Verifying DMG..."
hdiutil verify "$DMG_PATH"

echo ""
echo "Created: $DMG_PATH"
ls -lh "$DMG_PATH"
shasum -a 256 "$DMG_PATH"
