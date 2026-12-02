#!/bin/zsh
# Fetch the third-party sources this project builds against into ./vendor (git-ignored).
#   - BlackHole v0.7.1 (GPL-3.0): base of the "RemoteVoice Mic" driver (app/scripts/build-driver.sh)
#   - SayAll (GPL-3.0): reference for the Siri Remote voice protocol; its parser lives in
#     app/Sources/RemoteVoice/AppleRemoteXPCVoiceParser.swift
set -euo pipefail
ROOT=${0:A:h:h}
mkdir -p "$ROOT/vendor"

if [[ ! -d "$ROOT/vendor/blackhole-src/BlackHole" ]]; then
  mkdir -p "$ROOT/vendor/blackhole-src"
  git clone --depth 1 --branch v0.7.1 https://github.com/ExistentialAudio/BlackHole.git "$ROOT/vendor/blackhole-src/BlackHole"
fi
[[ "$(git -C "$ROOT/vendor/blackhole-src/BlackHole" rev-parse HEAD)" == e2b22aaaba4e507a097131704bf96dabc004d9cf ]] \
  || { echo "unexpected BlackHole revision"; exit 1; }

if [[ ! -d "$ROOT/vendor/sayall" ]]; then
  git clone --depth 1 https://github.com/HD838A/remote-mic-app.git "$ROOT/vendor/sayall"
fi
echo "vendor sources ready in $ROOT/vendor"
