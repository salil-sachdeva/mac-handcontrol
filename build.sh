#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT_DIR"

CONFIG="release"
INSTALL=false
OPEN_APP=false

for arg in "$@"; do
  case "$arg" in
    --debug) CONFIG="debug" ;;
    --install) INSTALL=true ;;
    --open) OPEN_APP=true ;;
    *)
      echo "Unknown option: $arg" >&2
      echo "Usage: ./build.sh [--debug] [--install] [--open]" >&2
      exit 1
      ;;
  esac
done

SWIFT_FLAGS=()
if [[ -n "${SWIFT_BUILD_ARGS:-}" ]]; then
  # shellcheck disable=SC2206
  SWIFT_FLAGS=(${SWIFT_BUILD_ARGS})
fi

echo "Building HandNav ($CONFIG)..."
swift build -c "$CONFIG" "${SWIFT_FLAGS[@]}"

BIN_DIR="$(swift build -c "$CONFIG" "${SWIFT_FLAGS[@]}" --show-bin-path)"
BIN_PATH="$BIN_DIR/HandNav"

APP_DIR="$ROOT_DIR/build/HandNav.app"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

cp "$BIN_PATH" "$APP_DIR/Contents/MacOS/HandNav"
cp "$ROOT_DIR/Info.plist.in" "$APP_DIR/Contents/Info.plist"
chmod +x "$APP_DIR/Contents/MacOS/HandNav"

if [[ -d "$ROOT_DIR/Icon/AppIcon.icon" ]] && xcrun --find actool >/dev/null 2>&1; then
  echo "Compiling AppIcon..."
  xcrun actool \
    --compile "$APP_DIR/Contents/Resources" \
    --app-icon AppIcon \
    --minimum-deployment-target 14.0 \
    --platform macosx \
    --output-partial-info-plist /tmp/handnav-icon-info.plist \
    "$ROOT_DIR/Icon/AppIcon.icon" >/dev/null
fi

IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/^[[:space:]]*[0-9]*)[[:space:]]*[A-F0-9]*[[:space:]]*"\(Apple Development:[^"]*\)"/\1/p' | head -n 1 || true)"
if [[ -z "$IDENTITY" ]]; then
  IDENTITY="-"
  echo "No Apple Development identity found; using ad-hoc signing."
else
  echo "Signing with: $IDENTITY"
fi

codesign --force --deep --sign "$IDENTITY" "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"
echo "Built and verified: $APP_DIR"

TARGET_APP="$APP_DIR"
if [[ "$INSTALL" == true ]]; then
  mkdir -p "$HOME/Applications"
  rm -rf "$HOME/Applications/HandNav.app"
  cp -R "$APP_DIR" "$HOME/Applications/HandNav.app"
  TARGET_APP="$HOME/Applications/HandNav.app"
  LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
  if [[ -x "$LSREGISTER" ]]; then
    "$LSREGISTER" -f "$TARGET_APP" >/dev/null 2>&1 || true
  fi
  echo "Installed to: $TARGET_APP"
fi

if [[ "$OPEN_APP" == true ]]; then
  open "$TARGET_APP"
fi
