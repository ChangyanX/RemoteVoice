#!/bin/zsh
# Build "RemoteVoice Mic" — a loopback virtual microphone (BlackHole v0.7.1 fork, GPL-3.0) — with clang only.
# Output: app/build/RemoteVoiceMic.driver   Install: sudo zsh app/scripts/install-driver.sh
#
# Differences from upstream BlackHole:
#   - own name / UIDs / bundle id / factory UUID (coexists with BlackHole and SayAll's driver)
#   - reports transport type USB instead of Virtual (some voice-input apps hide virtual devices)
#   - cannot become the system *alert* device
set -euo pipefail
ROOT=${0:A:h:h}
SRC=${BLACKHOLE_SRC:-$ROOT/../vendor/blackhole-src/BlackHole}
EXPECTED_COMMIT=e2b22aaaba4e507a097131704bf96dabc004d9cf   # BlackHole v0.7.1
NAME=RemoteVoiceMic
BUNDLE_ID=local.remotevoice.mic
FACTORY_UUID=5E31C6E0-B872-4EEA-A01C-12D11C4A0CBF
VERSION=${VERSION:-0.1.0}
SIGN_IDENTITY=${SIGN_IDENTITY:-"RemoteVoice Local Signing"}

[[ "$(git -C "$SRC" rev-parse HEAD)" == "$EXPECTED_COMMIT" ]] || { echo "unexpected BlackHole revision"; exit 1; }

BUILD="$ROOT/build"
OUT="$BUILD/$NAME.driver"
rm -rf "$OUT" "$BUILD/$NAME.c"
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources"

# Patch: transport type USB
sed 's/\*((UInt32\*)outData) = kAudioDeviceTransportTypeVirtual;/*((UInt32*)outData) = kAudioDeviceTransportTypeUSB;/' \
  "$SRC/BlackHole/BlackHole.c" > "$BUILD/$NAME.c"
grep -q 'kAudioDeviceTransportTypeUSB' "$BUILD/$NAME.c" || { echo "transport patch failed"; exit 1; }

clang -O2 -arch arm64 -arch x86_64 -mmacosx-version-min=13.0 -bundle -fvisibility=default \
  -DkDriver_Name='"RemoteVoiceMic"' \
  -DkHas_Driver_Name_Format=false \
  -DkDevice_Name='"RemoteVoice Mic"' \
  -DkManufacturer_Name='"RemoteVoice"' \
  -DkPlugIn_BundleID="\"$BUNDLE_ID\"" \
  -DkPlugIn_Icon='""' \
  -DkNumber_Of_Channels=2 \
  -DkCanBeDefaultSystemDevice=false \
  -framework CoreAudio -framework CoreFoundation -framework Accelerate \
  -o "$OUT/Contents/MacOS/$NAME" "$BUILD/$NAME.c"

cat > "$OUT/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>English</string>
  <key>CFBundleExecutable</key><string>$NAME</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleName</key><string>$NAME</string>
  <key>CFBundlePackageType</key><string>BNDL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>CFBundleSignature</key><string>????</string>
  <key>NSHumanReadableCopyright</key><string>Based on BlackHole by Existential Audio Inc. GPL-3.0</string>
  <key>CFPlugInFactories</key>
  <dict><key>$FACTORY_UUID</key><string>BlackHole_Create</string></dict>
  <key>CFPlugInTypes</key>
  <dict><key>443ABAB8-E7B3-491A-B985-BEB9187030DB</key><array><string>$FACTORY_UUID</string></array></dict>
</dict>
</plist>
EOF
cp "$SRC/LICENSE" "$OUT/Contents/Resources/LICENSE-BlackHole"

if [[ "$SIGN_IDENTITY" != "-" ]] && ! security find-certificate -c "$SIGN_IDENTITY" >/dev/null 2>&1; then SIGN_IDENTITY=-; fi
codesign --force --sign "$SIGN_IDENTITY" "$OUT"
echo "Built $OUT"
