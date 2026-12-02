#!/bin/zsh
# Build a downloadable RemoteVoice-<version>.dmg (Apple silicon) in ./dist:
#   RemoteVoice.app with libopus, the "RemoteVoice Mic" driver and the authorization script bundled
#   (installed from the app: Status & permissions → Install / repair components), an Applications link,
#   and a short install note. Apple's remote photo is never included (the app draws the remote instead).
# Needs: ./scripts/fetch-vendor.sh once, Homebrew `opus`.
set -euo pipefail
ROOT=${0:A:h:h}
VERSION=${VERSION:-0.1.0}
SIGN_IDENTITY=${SIGN_IDENTITY:-"RemoteVoice Local Signing"}
if [[ "$SIGN_IDENTITY" != "-" ]] && ! security find-certificate -c "$SIGN_IDENTITY" >/dev/null 2>&1; then SIGN_IDENTITY=-; fi
OPUS=${OPUS:-$(brew --prefix opus 2>/dev/null)/lib/libopus.0.dylib}
[[ -f "$OPUS" ]] || { echo "libopus not found (brew install opus)"; exit 1; }

STAGE="$ROOT/dist/stage"
rm -rf "$STAGE" && mkdir -p "$STAGE"

VERSION=$VERSION zsh "$ROOT/app/scripts/build-driver.sh"
VERSION=$VERSION DEST="$STAGE" KEEP_RUNNING=1 zsh "$ROOT/app/scripts/build-app.sh"
APP="$STAGE/RemoteVoice.app"

rm -f "$APP/Contents/Resources/siri-remote.png"                       # Apple's photo: never redistributed
ditto "$ROOT/app/build/RemoteVoiceMic.driver" "$APP/Contents/Resources/RemoteVoiceMic.driver"
cp "$ROOT/app/scripts/auth-once-per-login.sh" "$APP/Contents/Resources/"
cp "$ROOT/LICENSE" "$APP/Contents/Resources/LICENSE"
mkdir -p "$APP/Contents/Frameworks"
cp "$OPUS" "$APP/Contents/Frameworks/libopus.0.dylib"
chmod u+w "$APP/Contents/Frameworks/libopus.0.dylib"
install_name_tool -id @rpath/libopus.0.dylib "$APP/Contents/Frameworks/libopus.0.dylib"
codesign --force --sign "$SIGN_IDENTITY" "$APP/Contents/Frameworks/libopus.0.dylib"
codesign --force --sign "$SIGN_IDENTITY" --identifier local.remotevoice.app "$APP"
codesign --verify --deep --strict "$APP"

ln -s /Applications "$STAGE/Applications"
cat > "$STAGE/安装说明 Install.txt" <<TXT
RemoteVoice $VERSION — Apple Siri Remote (A2854) for Mac · Apple silicon · macOS 13+

1. 把 RemoteVoice 拖到「应用程序」(Applications)。
2. 打开它。第一次会被拦截（未经 Apple 公证）：打开「系统设置 → 隐私与安全性」，
   在底部点「仍要打开」。
3. 按提示点「安装」：输入一次管理员密码，安装虚拟麦克风驱动和蓝牙授权；
   然后在「系统设置 → 通用 → 设备管理」安装蓝牙调试描述文件。
4. 授予「辅助功能」和「输入监控」权限。完整步骤见 docs/SETUP.zh-CN.md。

1. Drag RemoteVoice to Applications.
2. Open it. macOS blocks it the first time (not notarized): open System Settings →
   Privacy & Security and click "Open Anyway" at the bottom.
3. Click "Install" when asked: one admin password installs the virtual microphone driver
   and the Bluetooth authorization; then install the Bluetooth tracing profile in
   System Settings → General → Device Management.
4. Grant Accessibility and Input Monitoring. Full guide: docs/SETUP.md

Source & license (GPL-3.0): https://github.com/ChangyanX/RemoteVoice
TXT

DMG="$ROOT/dist/RemoteVoice-$VERSION.dmg"
rm -f "$DMG"
hdiutil create -volname "RemoteVoice $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
shasum -a 256 "$DMG"
echo "Built $DMG"
