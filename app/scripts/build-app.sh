#!/bin/zsh
# Build RemoteVoice.app and install it to ~/Applications.
# The app must NOT live under ~/Documents / ~/Desktop / ~/Downloads: authd cannot read binaries there,
# which breaks the Bluetooth packet-logger authorization (-60008).
set -euo pipefail
ROOT=${0:A:h:h}
NAME=RemoteVoice
BUNDLE_ID=${BUNDLE_ID:-local.remotevoice.app}
VERSION=${VERSION:-0.1.0}
DEST=${DEST:-$HOME/Applications}

cd "$ROOT"
swift build -c release
BIN=$(swift build -c release --show-bin-path)/$NAME

APP="$DEST/$NAME.app"
[[ -n "${KEEP_RUNNING:-}" ]] || pkill -x "$NAME" 2>/dev/null || true
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$NAME"
# Local-only resources (e.g. the remote photo) — not redistributable, kept out of the repo
[[ -d "$ROOT/Resources" ]] && cp -R "$ROOT/Resources/." "$APP/Contents/Resources/"
# Our Bluetooth HCI tracing profile (no expiry), offered from the menu
cp "$ROOT/../profile/RemoteVoice-Bluetooth-HCI.mobileconfig" "$APP/Contents/Resources/"

cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>$NAME</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleName</key><string>$NAME</string>
  <key>CFBundleDisplayName</key><string>$NAME</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSBluetoothAlwaysUsageDescription</key><string>RemoteVoice connects and disconnects your Siri Remote and other paired remotes. / RemoteVoice 用来连接或断开你的 Siri Remote 及其他已配对的遥控器。</string>
  <key>NSHumanReadableCopyright</key><string>GPL-3.0-only</string>
</dict>
</plist>
EOF

# Stable local identity so macOS keeps Accessibility / Input Monitoring grants across rebuilds.
# Falls back to ad-hoc ("-") when the certificate is missing. For public release use a Developer ID identity.
SIGN_IDENTITY=${SIGN_IDENTITY:-"RemoteVoice Local Signing"}
if [[ "$SIGN_IDENTITY" != "-" ]] && ! security find-certificate -c "$SIGN_IDENTITY" >/dev/null 2>&1; then
  echo "warning: signing identity '$SIGN_IDENTITY' not found, using ad-hoc signature"
  SIGN_IDENTITY=-
fi
codesign --force --sign "$SIGN_IDENTITY" --identifier "$BUNDLE_ID" "$APP"
codesign -d -r- "$APP" 2>&1 | tail -1
echo "Installed $APP"
