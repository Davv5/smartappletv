#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/CouchRemote"

APP="$ROOT/CouchRemote.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$ROOT/App/Info.plist" "$APP/Contents/Info.plist"
cp "$BIN" "$APP/Contents/MacOS/CouchRemote"
chmod +x "$APP/Contents/MacOS/CouchRemote"

SIGN_IDENTITY="${COUCHREMOTE_SIGN_IDENTITY:-Apple Development: helpdav5@gmail.com (VGN3EFF8K5)}"
ENTITLEMENTS="$ROOT/App/CouchRemote.entitlements"

codesign --remove-signature "$APP/Contents/MacOS/CouchRemote" 2>/dev/null || true
# Do not use the hardened runtime: MultitouchSupport callbacks get killed under it.
if ! codesign --force --deep --entitlements "$ENTITLEMENTS" --sign "$SIGN_IDENTITY" "$APP"; then
  echo "falling back to ad-hoc sign"
  codesign --force --deep --entitlements "$ENTITLEMENTS" --sign - "$APP"
fi

echo "$APP"
