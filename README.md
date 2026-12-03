<p align="center"><img src="docs/images/icon.png" width="128" alt="RemoteVoice icon"></p>

# RemoteVoice

Turn an **Apple Siri Remote (3rd generation, A2854, USB‑C)** into a programmable Mac remote — with
**push‑to‑talk through the remote's own microphone**.

把 **Apple Siri Remote（第三代 A2854）** 变成可编程的 Mac 遥控器，并且可以**用遥控器自带的麦克风按住说话**，交给豆包输入法等语音输入法转成文字。

> Personal open-source project. It relies on reverse‑engineered behaviour and private macOS APIs, so it can
> break with macOS updates. Not affiliated with Apple, ByteDance (Doubao) or SayAll.

**New here? Follow the step-by-step guide: [Setup from scratch](docs/SETUP.md) · [从零开始设置（中文）](docs/SETUP.zh-CN.md)**

![Button mapping](docs/images/button-mapping.png)

## Features

- **Push‑to‑talk with the remote's microphone** — hold the Siri button: the remote's voice (Opus over BLE)
  is decoded and played into a virtual microphone, **RemoteVoice Mic**, while Fn is held to trigger the
  voice input of an IME such as Doubao (豆包输入法, “long‑press Fn”).
- **Button mapping** — single / double / long press, repeat‑while‑held; shortcuts, media keys, open app or
  URL, type text, shell commands, mouse clicks, **macros**.
- **Per‑app profiles** — mappings switch with the frontmost app (examples included for Claude Code in
  Terminal, Claude, ChatGPT, VS Code, Safari, Chrome).
- **Touchpad** — cursor (with acceleration; pressing right after pointing = click / drag, otherwise the press is Select), scrolling, swipe gestures.
- **Settings window** with a clickable remote map, macros editor, export / import of all settings,
  battery level, Chinese / English UI, Dock + menu bar.

## Screenshots

| Choosing an action | Macros |
|---|---|
| ![Action editor](docs/images/action-editor.png) | ![Macros](docs/images/macros.png) |
| **Touchpad** | **Status & permissions** |
| ![Touchpad](docs/images/touchpad.png) | ![Status](docs/images/status.png) |

## How it works

| Part | Mechanism |
|---|---|
| Buttons | `IOHIDManager` on the remote's consumer‑control interface; macOS's own handling is suppressed per device with a `UserKeyMapping` to "no event" |
| Touchpad | private `MultitouchSupport.framework` (the remote is family 145); its HID digitizer interface is silent |
| Microphone | macOS's private `com.apple.bluetooth.BTPacketLogger` XPC service streams HCI packets; voice frames are ATT notifications carrying Opus (16 kHz mono), decoded with libopus |
| Virtual mic | **RemoteVoice Mic**, a loopback driver built from [BlackHole](https://github.com/ExistentialAudio/BlackHole) v0.7.1 (reports USB transport so voice‑input apps list it) |
| Battery | macOS accessory power sources (same as `pmset -g accps`) |

HCI tracing only runs when a configuration profile enables Bluetooth stack debugging. This repo includes a
minimal one without expiry: [`profile/RemoteVoice-Bluetooth-HCI.mobileconfig`](profile/RemoteVoice-Bluetooth-HCI.mobileconfig).

## Requirements

- macOS 13 or later (developed on macOS 27, Apple silicon), Siri Remote A2854 paired with the Mac
  (hold **Back** + **Volume Up** for 5 s near the Mac)
- Xcode Command Line Tools (`xcode-select --install`), Homebrew `opus` (`brew install opus`)
- Admin rights (driver install, authorization rule, profile)

## Download

Prebuilt **[RemoteVoice DMG](https://github.com/ChangyanX/RemoteVoice/releases/latest)** (Apple silicon, macOS 13+). It is not notarized by Apple:

1. Drag **RemoteVoice** to **Applications** and open it. When macOS blocks it, go to **System Settings →
   Privacy & Security** and click **Open Anyway**.
2. Click **Install** when RemoteVoice asks: one admin password installs the "RemoteVoice Mic" driver and
   the Bluetooth authorization, then install the Bluetooth tracing profile in **System Settings → General →
   Device Management**. (Later: *Status & permissions → Install / repair components*.)
3. Continue with [docs/SETUP.md](docs/SETUP.md) from step 9 (permissions and voice input).

The download shows a drawn remote instead of Apple's product photo.

## Build & install

The short version is below; the full walkthrough with checks and troubleshooting is in
[docs/SETUP.md](docs/SETUP.md) / [docs/SETUP.zh-CN.md](docs/SETUP.zh-CN.md).

```bash
scripts/fetch-vendor.sh                 # BlackHole v0.7.1 (+ SayAll reference) into ./vendor
app/scripts/build-driver.sh             # builds app/build/RemoteVoiceMic.driver
sudo zsh app/scripts/install-driver.sh  # installs the virtual mic, restarts Core Audio
app/scripts/build-app.sh                # builds & installs ~/Applications/RemoteVoice.app
```

Then:

1. **Install the Bluetooth tracing profile**: open `profile/RemoteVoice-Bluetooth-HCI.mobileconfig`, then
   System Settings → General → Device Management → Install (it is unsigned; macOS will say so).
2. **Authorization rule** for the packet logger (choose one):
   - `sudo zsh app/scripts/auth-once-per-login.sh` — admin password once per login session
   - `sudo zsh app/scripts/auth-require-password.sh` — admin password every time RemoteVoice starts
3. Launch RemoteVoice and grant **Accessibility** and **Input Monitoring** when asked.
4. In your voice‑input app (e.g. Doubao IME) choose **RemoteVoice Mic** as the microphone and
   **long‑press Fn** as the voice shortcut.

The app must live outside `~/Documents` / `~/Desktop` / `~/Downloads` (the authorization service can't
verify binaries there). `build-app.sh` signs with a local identity named "RemoteVoice Local Signing" if it
exists (keeps permission grants across rebuilds), otherwise ad‑hoc.

Optional: put a picture of the remote at `app/Resources/siri-remote.png` to replace the drawn one in the
settings window (not included — Apple product photos are not redistributable).

## Privacy & security

- While the profile is installed, Bluetooth HCI traffic of this Mac can be read by a process that holds the
  `com.apple.PacketLogger.HCI` right. RemoteVoice parses it in memory only and keeps nothing but the decoded
  voice it plays into the virtual mic; nothing leaves your Mac.
- With `auth-once-per-login.sh`, other programs in the same login session can obtain that right without a
  prompt after you entered the password once. Use `auth-require-password.sh` if that matters to you.
- Logs (`~/Library/Logs/RemoteVoice/runtime.log`) contain button / state events only, never audio.

## Uninstall

```bash
sudo zsh app/scripts/install-driver.sh uninstall
sudo zsh app/scripts/auth-require-password.sh   # or: sudo security authorizationdb remove com.apple.PacketLogger.HCI
rm -rf ~/Applications/RemoteVoice.app ~/Library/"Application Support"/RemoteVoice
```

Remove “RemoteVoice Bluetooth HCI” in System Settings → General → Device Management.

## Repository layout

- `app/` — the RemoteVoice app (Swift Package), scripts for app, driver, icon and authorization
- `profile/` — Bluetooth HCI tracing profile
- `probe/` — small programs used to reverse‑engineer the remote (HID, touch, HCI voice)
- `NOTES.md` — development notes (Chinese)

## License & credits

GPL‑3.0 — see [LICENSE](LICENSE).

- The virtual microphone is a fork of **BlackHole** by Existential Audio Inc. (GPL‑3.0).
- `AppleRemoteXPCVoiceParser.swift` is taken from **SayAll** /
  [HD838A/remote-mic-app](https://github.com/HD838A/remote-mic-app) (GPL‑3.0), which pioneered capturing the
  Siri Remote's voice on macOS.
- Apple, Siri, Siri Remote and macOS are trademarks of Apple Inc.
