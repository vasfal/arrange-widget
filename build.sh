#!/bin/bash
# Build ArrangeDisplays and assemble a menu-bar .app bundle.
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="ArrangeDisplays"
CONFIG="${1:-release}"

echo "▸ Building ($CONFIG)…"
swift build -c "$CONFIG"

BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path 2>/dev/null | tail -1)"
BIN="$BIN_DIR/$APP_NAME"
APP="$APP_NAME.app"
CONTENTS="$APP/Contents"

echo "▸ Assembling ${APP}…"
rm -rf "$APP"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"
cp "$BIN" "$CONTENTS/MacOS/$APP_NAME"

cat > "$CONTENTS/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>            <string>$APP_NAME</string>
    <key>CFBundleDisplayName</key>     <string>Arrange Displays</string>
    <key>CFBundleIdentifier</key>      <string>com.local.arrangedisplays</string>
    <key>CFBundleVersion</key>         <string>1.0</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleExecutable</key>      <string>$APP_NAME</string>
    <key>CFBundlePackageType</key>     <string>APPL</string>
    <key>LSMinimumSystemVersion</key>  <string>13.0</string>
    <key>LSUIElement</key>             <true/>
    <key>NSHighResolutionCapable</key> <true/>
</dict>
</plist>
PLIST

# Ad-hoc sign so Gatekeeper/TCC treat it as a stable identity.
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true

echo "▸ Done: $(pwd)/$APP"
echo "  Run with:  open $APP    (or: ./$CONTENTS/MacOS/$APP_NAME for console logs)"
