#!/bin/zsh
# Install / uninstall the RemoteVoice Mic driver. Needs admin:  sudo zsh install-driver.sh [uninstall]
set -euo pipefail
ROOT=${0:A:h:h}
DEST=/Library/Audio/Plug-Ins/HAL/RemoteVoiceMic.driver
if [[ "${1:-}" == "uninstall" ]]; then
  rm -rf "$DEST"
  echo "removed $DEST"
else
  rm -rf "$DEST"
  ditto "$ROOT/build/RemoteVoiceMic.driver" "$DEST"
  chown -R root:wheel "$DEST"
  echo "installed $DEST"
fi
# Restart Core Audio so the driver is (un)loaded. Audio drops for ~1 s.
launchctl kickstart -k system/com.apple.audio.coreaudiod 2>/dev/null || killall coreaudiod
echo "Core Audio restarted"
