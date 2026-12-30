#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TARGET="${1:-macos}"
OUT_DIR="$ROOT_DIR/dist/frameworks"
mkdir -p "$OUT_DIR"

check_gomobile() {
  if ! command -v gomobile >/dev/null 2>&1; then
    cat >&2 <<'MSG'
Error: 'gomobile' is not installed.
Install it with:
  go install golang.org/x/mobile/cmd/gomobile@latest
  go install golang.org/x/mobile/cmd/gobind@latest
  gomobile init
MSG
    exit 1
  fi
}

case "$TARGET" in
  macos)
    if ! xcodebuild -version >/dev/null 2>&1; then
      echo "Error: Full Xcode is required to build a macOS .xcframework (xcodebuild failed)." >&2
      echo "Install Xcode from the App Store / Apple Developer portal, then run:" >&2
      echo "  sudo xcode-select -s /Applications/Xcode.app/Contents/Developer" >&2
      exit 1
    fi
    check_gomobile
    echo "==> Building OutlineCraftBridge.xcframework (macOS)..."
    (
      cd "$ROOT_DIR/bridge"
      gomobile bind \
        -target=macos \
        -prefix=Mobile \
        -ldflags='-s -w' \
        -o "$OUT_DIR/OutlineCraftBridge.xcframework" \
        ./mobile
    )
    echo "Built: $OUT_DIR/OutlineCraftBridge.xcframework"
    echo "Add this framework to both the macOS app target (optional) and VpnExtension target in Xcode."
    ;;

  android)
    if [ -z "${ANDROID_HOME:-}" ] && [ -z "${ANDROID_SDK_ROOT:-}" ]; then
      echo "Error: Set ANDROID_HOME (and install NDK via Android Studio SDK Manager) before building the Android .aar." >&2
      exit 1
    fi
    check_gomobile
    echo "==> Building outlinecraftbridge.aar (Android)..."
    (
      cd "$ROOT_DIR/bridge"
      gomobile bind \
        -target=android \
        -androidapi=24 \
        -ldflags='-s -w' \
        -o "$OUT_DIR/outlinecraftbridge.aar" \
        ./mobile
    )
    echo "Built: $OUT_DIR/outlinecraftbridge.aar"
    ;;

  -h|--help)
    cat <<'USAGE'
Usage: ./scripts/build-xcframework.sh [macos|android]

Builds the platform-neutral Go packet-tunnel engine (bridge/mobile) via gomobile bind:
  macos    -> dist/frameworks/OutlineCraftBridge.xcframework (requires full Xcode)
  android  -> dist/frameworks/outlinecraftbridge.aar (requires Android SDK + NDK)
USAGE
    ;;

  *)
    echo "Unknown target: $TARGET (expected 'macos' or 'android')" >&2
    exit 1
    ;;
esac
