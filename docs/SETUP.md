# Setting up RemoteVoice from scratch

This guide takes you from a Siri Remote fresh out of the box to "hold the Siri button, speak, and the text
appears". It takes about 20–30 minutes. Steps that need an administrator password are marked 🔐.

> 中文版：[SETUP.zh-CN.md](SETUP.zh-CN.md)

> **Don't want to build from source?** Pair the remote (step 1), then download the
> [RemoteVoice DMG](https://github.com/ChangyanX/RemoteVoice/releases/latest) (Apple silicon), drag it to Applications and open it. If macOS blocks it, click
> **Open Anyway** in System Settings → Privacy & Security. Click **Install** when RemoteVoice asks — that
> covers steps 5–8 with one admin password, plus the profile in System Settings → General → Device
> Management — then continue at **step 9**.

---

## 0. What you need

| | |
|---|---|
| Mac | macOS 13 or later (developed and tested on macOS 27, Apple silicon) |
| Remote | **Apple Siri Remote, 3rd generation (A2854, USB‑C)**, charged |
| Account | an **administrator** account (driver, profile and authorization rule) |
| Voice input | an input method with "hold a key to talk" and a selectable microphone — e.g. [Doubao IME](https://shurufa.doubao.com/) |

> If the remote is paired with an Apple TV, pairing it with the Mac unpairs it from the Apple TV.

---

## 1. Pair the remote with the Mac

1. Open **System Settings → Bluetooth** and keep it open.
2. Hold the remote next to the Mac and **press and hold Back (<) + Volume Up for about 5 seconds**.
3. **Apple Siri Remote** appears in the list as *Connected*.

Check — this shows the remote's battery once it is connected:

```bash
pmset -g accps | grep -i "siri remote"
```

---

## 2. Install the developer tools

```bash
xcode-select --install          # Command Line Tools (says so if already installed)
```

Install [Homebrew](https://brew.sh) if you don't have it, then:

```bash
brew install opus git           # opus decodes the remote's voice
```

---

## 3. Get the source

The source can live anywhere (the built app is installed to `~/Applications`).

```bash
git clone https://github.com/ChangyanX/RemoteVoice.git
cd RemoteVoice
scripts/fetch-vendor.sh         # BlackHole v0.7.1 and other third-party sources into vendor/
```

---

## 4. (Recommended) Create a local code-signing certificate

With it, macOS treats every rebuild as the same app, so you **don't have to grant Accessibility and Input
Monitoring again** after each build.

1. Open **Keychain Access** → menu **Keychain Access → Certificate Assistant → Create a Certificate…**
2. Name: **`RemoteVoice Local Signing`** (exactly)
3. Identity Type: **Self-Signed Root**; Certificate Type: **Code Signing**
4. Create

Skipping this works too — you'll just re-grant the permissions after each rebuild.

---

## 5. Install the virtual microphone "RemoteVoice Mic" 🔐

```bash
app/scripts/build-driver.sh
sudo zsh app/scripts/install-driver.sh
```

Audio drops for about a second while Core Audio restarts.

Check: **Audio MIDI Setup** (Applications → Utilities) lists **RemoteVoice Mic**.

---

## 6. Install the Bluetooth tracing profile 🔐

The remote's voice is only available through macOS's Bluetooth stack tracing; this profile switches it on
(**no expiry**).

```bash
open profile/RemoteVoice-Bluetooth-HCI.mobileconfig
```

Then **System Settings → General → Device Management** (called *Profiles* on older macOS) → select
**RemoteVoice Bluetooth HCI** → **Install**. It is unsigned; confirm and enter your password.

> Apple's own "Bluetooth Logging for macOS" profile works as well but expires after 3 days. One of the two is enough.

---

## 7. Authorize Bluetooth capture 🔐

Pick one:

```bash
sudo zsh app/scripts/auth-once-per-login.sh     # recommended: password once per login
```

```bash
sudo zsh app/scripts/auth-require-password.sh   # stricter: password every time RemoteVoice starts
```

See *Privacy & security* in the README for the trade-off.

---

## 8. Build and launch RemoteVoice

```bash
app/scripts/build-app.sh                         # installs ~/Applications/RemoteVoice.app
open ~/Applications/RemoteVoice.app
```

It appears in the **Dock** and in the **menu bar** (remote icon).

---

## 9. Grant permissions

macOS asks on first launch. In **System Settings → Privacy & Security** turn on:

- **Accessibility** → RemoteVoice (to send keys and mouse events)
- **Input Monitoring** → RemoteVoice (to read the remote's buttons)

Then **quit and reopen** RemoteVoice.

The first time the remote's microphone connects, macOS asks for your **password** (with the once-per-login
rule from step 7 it won't ask again until you log out).

---

## 10. Set up your voice input (Doubao IME as the example)

1. Install Doubao IME and add it in **System Settings → Keyboard → Input Sources**.
2. In Doubao's settings:
   - **Voice shortcut**: **long-press Fn**
   - **Microphone**: **RemoteVoice Mic**

> Hold-to-talk currently holds **Fn**. Any voice input that can use "hold Fn to talk" with a selectable
> microphone works the same way.

---

## 11. Check that everything is ready

Click the remote icon in the menu bar:

| Item | Should show |
|---|---|
| Remote | Connected ✅ |
| Remote microphone | Ready ✅ |
| Bluetooth logging profile | RemoteVoice profile · no expiry ✅ |
| Virtual microphone | RemoteVoice Mic ✅ |
| Accessibility / Input Monitoring | Granted ✅ |

Then try it:

1. Open Notes and switch to Doubao IME.
2. **Hold the Siri button (on the right edge), speak into the remote, release** — the text appears.
3. Arrows, Select, Back, volume; slide on the clickpad to move the pointer, **press the clickpad to click**.
4. **Power** cycles the touchpad mode: cursor → scroll → swipe.
5. **Long-press TV** opens RemoteVoice's settings.

---

## 12. Make it yours

Open Settings (Dock icon, menu bar → *Settings…*, or ⌘,):

- **Button Mapping** — click *Single / Double / Long press* on any card and pick an action below;
  *While held* sets repeat.
- **App profiles** — *New profile for an app…*; it applies whenever that app is in front (examples for
  Claude Code in Terminal, Claude, ChatGPT, VS Code are included).
- **Macros** — several actions in a row, e.g. *Select all → Copy*.
- **Touchpad** — speed, acceleration, natural scrolling, swipe actions.
- **Export / Import** — *Status & permissions* page or the menu bar; move all settings to another Mac.
- **Launch at login**, **Show in Dock**, **Language (中文 / English)**.

---

## Troubleshooting

| Symptom | Fix |
|---|---|
| Remote microphone: "Apple's Bluetooth logging profile is required" | Step 6 isn't done — check Device Management |
| "The authorization service can't verify the app" | The app must not be in Documents / Desktop / Downloads; install with `build-app.sh` |
| "Bluetooth capture authorization was rejected" | Run step 7 again |
| Volume also changes the system volume | Menu → *Pause button mapping* off and on again, or reconnect the remote |
| Virtual microphone "not responding" | `sudo launchctl kickstart -k system/com.apple.audio.coreaudiod` |
| Buttons do nothing | Check both permissions from step 9 (re-grant after rebuilding without step 4) |
| Remote not connected | Press any button to wake it; otherwise repeat step 1 |

The log is `~/Library/Logs/RemoteVoice/runtime.log` (menu → *Open log*); it contains button and state events
only, never audio.
