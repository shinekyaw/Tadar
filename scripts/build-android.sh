#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ANDROID_DIR="$ROOT_DIR/android"
AAR_PATH="$ANDROID_DIR/app/libs/outlinecraftbridge.aar"

export ANDROID_HOME="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}"
if [ ! -d "$ANDROID_HOME" ]; then
  echo "Error: ANDROID_HOME not found at '$ANDROID_HOME'." >&2
  exit 1
fi

if [ -z "${ANDROID_NDK_HOME:-}" ]; then
  if [ -d "$ANDROID_HOME/ndk/28.2.13676358" ]; then
    export ANDROID_NDK_HOME="$ANDROID_HOME/ndk/28.2.13676358"
  elif [ -d "$ANDROID_HOME/ndk" ]; then
    FIRST_NDK="$(find "$ANDROID_HOME/ndk" -mindepth 1 -maxdepth 1 -type d | sort -V | tail -n 1)"
    if [ -n "$FIRST_NDK" ]; then
      export ANDROID_NDK_HOME="$FIRST_NDK"
    fi
  fi
fi

if [ -z "${JAVA_HOME:-}" ] && [ -d "/opt/homebrew/opt/openjdk@17" ]; then
  export JAVA_HOME="/opt/homebrew/opt/openjdk@17"
fi

export PATH="${JAVA_HOME:+$JAVA_HOME/bin:}$HOME/go/bin:$ANDROID_HOME/platform-tools:$PATH"

if ! command -v gomobile >/dev/null 2>&1; then
  echo "Error: 'gomobile' not found. Install with:" >&2
  echo "  go install golang.org/x/mobile/cmd/gomobile@latest" >&2
  echo "  go install golang.org/x/mobile/cmd/gobind@latest" >&2
  exit 1
fi

echo "==> 1/3 Building Go Outline SDK AAR (outlinecraftbridge.aar)..."
mkdir -p "$ANDROID_DIR/app/libs"
(
  cd "$ROOT_DIR/bridge"
  gomobile bind \
    -target=android \
    -androidapi=24 \
    -ldflags='-s -w' \
    -o "$AAR_PATH" \
    ./mobile
)

echo "sdk.dir=$ANDROID_HOME" > "$ANDROID_DIR/local.properties"

GRADLE_BIN=""
if [ -x "$ANDROID_DIR/gradlew" ]; then
  GRADLE_BIN="$ANDROID_DIR/gradlew"
elif command -v gradle >/dev/null 2>&1; then
  GRADLE_BIN="$(command -v gradle)"
else
  CACHED_GRADLE="$(find "$HOME/.gradle/wrapper/dists" -name gradle -type f -perm -u+x 2>/dev/null | sort -V | tail -n 1 || true)"
  if [ -n "$CACHED_GRADLE" ]; then
    GRADLE_BIN="$CACHED_GRADLE"
  fi
fi

if [ -z "$GRADLE_BIN" ]; then
  echo "Error: Gradle not found. Install Gradle or open android/ in Android Studio." >&2
  exit 1
fi

echo "==> 2/3 Running Android unit tests..."
(
  cd "$ANDROID_DIR"
  "$GRADLE_BIN" testDebugUnitTest --no-daemon
)

echo "==> 3/3 Building debug APK..."
(
  cd "$ANDROID_DIR"
  "$GRADLE_BIN" assembleDebug --no-daemon
)

APK_PATH="$ANDROID_DIR/app/build/outputs/apk/debug/app-debug.apk"
VERSION_NAME="$(sed -n 's/.*versionName = "\([^"]*\)".*/\1/p' "$ANDROID_DIR/app/build.gradle.kts" | head -n 1)"
VERSION_NAME="${VERSION_NAME:-1.1.0}"
OUT_APK="$ROOT_DIR/dist/Tadar-${VERSION_NAME}-android-debug.apk"
mkdir -p "$ROOT_DIR/dist"
cp "$APK_PATH" "$OUT_APK"
echo "Built APK: $OUT_APK"
