# Riptide

[![CI](https://github.com/ivansandev/riptide/actions/workflows/ci.yml/badge.svg)](https://github.com/ivansandev/riptide/actions/workflows/ci.yml)
[![Latest release](https://img.shields.io/github/v/release/ivansandev/riptide)](https://github.com/ivansandev/riptide/releases/latest)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

A native macOS app for the **Attack Shark R1** mouse. It replaces the Windows-only vendor
software and adds the things a Mac expects from a mouse.

- **Sensitivity** – up to six DPI stages (50–18 000 DPI), active stage, angle snapping, ripple control
- **Polling rate** – 125 / 250 / 500 / 1000 Hz
- **Buttons** – remap the six top and side buttons to clicks, DPI controls, media keys, macOS actions
  (Mission Control, App Exposé, Spaces, …) or any recorded keyboard shortcut
- **Battery** – live level in the menu bar and a notification when it runs low
- **Power** – sleep and deep-sleep timers, switch debounce ("key response") time
- **Smooth scrolling** – trackpad-like glide for the wheel, with independent direction reversal
- **Gestures** – hold the back (or forward / wheel) button and move the mouse to open Mission
  Control or App Exposé, switch Spaces, or send any shortcut; a plain click still goes back
- **Menu bar** – quick DPI and polling-rate switching; an on-screen readout when the DPI button is pressed

- **Bluetooth** – recognises the mouse in Bluetooth mode and shows its battery; smooth scrolling
  and gestures work there too

Everything except smooth scrolling and gestures is stored on the mouse itself, so it keeps working on
other computers and when Riptide is not running.

## Install

Requires macOS 14 Sonoma or later, on Apple silicon or Intel.

- **Download** the latest `Riptide-x.y.z.dmg` from [Releases](https://github.com/ivansandev/riptide/releases/latest),
  open it and drag Riptide to Applications. Releases are signed with a Developer ID and notarized by Apple.
- **Homebrew:** `brew install --cask ivansandev/tap/riptide`

Riptide updates itself: it checks once a day and asks before installing, or installs quietly if you
switch that on in **General › Updates**.

## Build and run from source

Requires macOS 14 or later and Xcode 16 or later.

```bash
Scripts/build-app.sh            # builds build/Riptide.app
Scripts/build-app.sh --install  # also copies it to /Applications
```

```bash
swift test                      # protocol and scroll-engine tests
RIPTIDE_HARDWARE=1 swift test --filter HardwareTests   # round-trip against a connected mouse (restores all settings)
```

`riptidectl` is a small command-line companion inside the bundle
(`Riptide.app/Contents/MacOS/riptidectl`): `status`, `watch`, `dpi 800,1600,3200 2`, `stage 2`, `hz 1000`.
The receiver serves one program at a time, so quit Riptide (and the vendor app) before using it.

### Permissions

- **Accessibility** – only for smooth scrolling, wheel reversal and gestures, which rewrite mouse events
  as they arrive. macOS asks the first time you switch the feature on.
- **Notifications** – for the low-battery alert.
- **Bluetooth** – only if you use the mouse in Bluetooth mode, to read its battery level.

### Bluetooth mode

Over Bluetooth the R1 identifies itself as `R1mouse1` (borrowing Microsoft's vendor ID `045e:0040`)
and offers no configuration channel: its HID descriptor has no feature reports, and its only vendor
GATT service (`FEE0`) is a leftover demo from the radio SDK. Settings therefore have to be changed
over 2.4G or the cable; the mouse keeps them when it switches to Bluetooth. Bluetooth Low Energy
also caps the report rate: the R1 reports every 8 ms (about 125 Hz), close to the protocol's 7.5 ms
minimum, so use the receiver for 500–1000 Hz. The mouse also exposes TI's over-the-air firmware
update service (`F000FFC0-…`); Riptide never touches it.

Talking to the mouse needs no permission: the app opens only the receiver's vendor HID
collection, never its keyboard or pointer interfaces.

## Layout

| Path | Purpose |
| --- | --- |
| `Sources/SharkKit` | Protocol codec and HID transport. No UI; fully unit-tested. |
| `Sources/Riptide` | The SwiftUI app: model, panes, menu bar, smooth scrolling, gestures, alerts. |
| `Sources/riptidectl` | Command-line tool built on SharkKit. |
| `Scripts` | App bundling, signing, releases and icon rendering. |

## Protocol notes

The R1 exposes a vendor HID collection (usage page `0x0B`) on its 2.4G receiver
(`1d57:fa60`) and on the cable (`1d57:fa61`). Configuration travels as **feature reports**;
status arrives as **input report `0x03`**. Everything below was confirmed on real hardware.

Every configuration report starts `[id, total length, 0x01]`. Checksums are the 16-bit
big-endian sum of the payload bytes.

| Report | Length | Contents |
| --- | --- | --- |
| `0x04` DPI | 56 | `[3]` angle snap · `[4]` ripple · `[5]` enabled-stage mask · `[6]=[7]` high-range mask · `[8…15]` stage codes · `[16…23]` mid-range flags · `[24]` active stage (1-based) · `[25…48]` stage colours · `[49]=0x02` · `[50…51]` sum of `[3…49]` |
| `0x05` Power | 15 | `[4]` hi-nibble + `[5]` hi-nibble = deep sleep minutes · `[9]` sleep in half-minutes · `[10]` key response in 2 ms units · `[11…12]` sum of `[3…10]` |
| `0x06` Polling | 9 | `[3]` = `08/04/02/01` for 125/250/500/1000 Hz · `[4]` = `~[3]` |
| `0x08` Buttons | 59 | 18 slots × 3 bytes from `[3]` · `[57…58]` sum of `[3…56]` |
| `0x0B` Info | 8 | `[3]` model id (`0x10` = R1) |

**DPI codes** are table lookups (`DPICodec.swift`): 50-DPI steps to 10 000, then 100-DPI steps
with a per-stage flag (10 100–12 000) or a bit in the high-range mask (12 100–18 000).

**Button slots** used by the R1: 1 left, 2 right, 3 wheel, 4 DPI button, 7 forward, 8 back.
Slot 5 (`0x3C`, the mode switch) and the rest are written back unchanged. Slot bytes are
`[action, modifiers, key]`: `01` disabled, `02–06` left/right/middle/back/forward, `07` double
click, `09/0A` scroll up/down, `0D/0E/0F` DPI cycle/up/down, `16–1C` media keys, and `11` for a
keyboard shortcut (modifier bits: 1 Ctrl, 2 Shift, 4 Option, 8 Command; key = HID usage).

**Writing.** Send the feature report; the receiver answers with input report
`03 10 50 <status> <report id>` (status `00` accepted, `01` rejected, e.g. bad checksum),
typically within 20–300 ms.

**Reading back.** Send `A0 <id> <length> 00 01 00 00 00`, wait, then read report `0xA0` once:
byte 1 = `01` means the data is ready and a GET of `<id>` returns it. A moving mouse answers in
about 60 ms; an idle one needs about 250 ms. Reading `0xA0` too early cancels the request, so
back off instead of polling.

**Status.** `03 10 40 <awake> <level>` every two seconds, level 1–10 in tenths of a charge
(it flickers between neighbouring steps, hence `BatteryFilter`). `03 10 10 <stage>` when the
DPI button changes stage.

**Never touch** report `0x10` (reboots into the USB bootloader) or `0x0C` (factory reset).
The transport refuses both.

## Privacy

Riptide collects nothing. It has no analytics and no accounts. The only network request it makes is
the daily update check, which downloads a small list of releases from GitHub; system profiling in the
updater is switched off. Settings stay on your Mac and on the mouse.

## Acknowledgements

The wire format was pieced together from these open-source projects and then verified and
extended (read-back timing, acknowledgements, battery behaviour) against a real R1:
[wolfs-shark-r1-rework](https://github.com/IsmarWolf/wolfs-shark-r1-rework),
[attack-shark-r1-driver](https://github.com/xb-bx/attack-shark-r1-driver),
[Attack-Shark-R1-Linux](https://github.com/ThachRC/Attack-Shark-R1-Linux),
[attack-shark-x11-driver](https://github.com/HarukaYamamoto0/attack-shark-x11-driver),
[attack-shark-linux](https://github.com/iago-fragnan/attack-shark-linux) and
[OpenMouse mouse-protocol #297](https://github.com/OpenMouse-Project/mouse-protocol/issues/297).

Riptide's code is an independent implementation. The DPI code table (`DPICodec.swift`) records
values the mouse firmware dictates; they were cross-checked between two of the projects above and
against a real R1. Sparkle provides the updater ([MIT-style license](https://github.com/sparkle-project/Sparkle/blob/2.x/LICENSE)).

## License and trademarks

Riptide is released under the [MIT License](LICENSE). It is provided as is, without warranty: it
writes settings to your mouse, and while it refuses the commands that update firmware or reset the
device, use it at your own risk.

Riptide is an independent project, not affiliated with, endorsed by or sponsored by Attack Shark.
"Attack Shark" and "R1" are used only to say which hardware Riptide works with; all trademarks
belong to their owners. The reverse engineering behind Riptide was done for interoperability, by
observing the USB traffic of a mouse the author owns; no vendor software was decompiled and no
vendor code or firmware is distributed.
