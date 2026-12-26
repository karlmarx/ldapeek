#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "Error: scripts/bundle.sh must be run on macOS." >&2
    exit 1
fi

APP_NAME="LDAPeek"
APP_DIR="$REPO_ROOT/${APP_NAME}.app"
ZIP_NAME="${1:-${APP_NAME}.zip}"
ZIP_PATH="$REPO_ROOT/$ZIP_NAME"

echo "Building ${APP_NAME} (release)..."
swift build -c release --package-path "$REPO_ROOT"

BIN_DIR="$(swift build -c release --package-path "$REPO_ROOT" --show-bin-path)"
EXECUTABLE_SRC="$BIN_DIR/LDAPeekApp"

if [[ ! -f "$EXECUTABLE_SRC" ]]; then
    echo "Error: built binary not found at $EXECUTABLE_SRC" >&2
    exit 1
fi

rm -rf "$APP_DIR" "$ZIP_PATH"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

cp "$EXECUTABLE_SRC" "$APP_DIR/Contents/MacOS/$APP_NAME"
chmod 755 "$APP_DIR/Contents/MacOS/$APP_NAME"
cp "$REPO_ROOT/Resources/Info.plist" "$APP_DIR/Contents/Info.plist"
printf 'APPL????' > "$APP_DIR/Contents/PkgInfo"

echo "Ad-hoc signing ${APP_NAME}.app (hardened runtime, no sandbox)..."
codesign --force --options runtime --sign - "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"

echo "Creating ${ZIP_NAME}..."
ditto -c -k --keepParent "$APP_DIR" "$ZIP_PATH"

echo "Bundled $APP_DIR and $ZIP_PATH"
