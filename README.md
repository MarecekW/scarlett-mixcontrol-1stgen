<div align="center">

<img src="Sources/ScarlettApp/Resources/AppIcon.png" alt="App icon" width="160" height="160" />

<h1>Scarlett MixControl</h1>
<h3>Community Edition</h3>

A native macOS replacement for Focusrite's discontinued <strong>MixControl 1.10.6</strong>,<br/>
for the <strong>1st-generation Scarlett 8i6, 6i6, 18i6, 18i8 and 18i20</strong>.

<br/>

<a href="https://github.com/MarecekW/scarlett-mixcontrol-1stgen/releases/latest">
  <img alt="Download latest" src="https://img.shields.io/github/v/release/MarecekW/scarlett-mixcontrol-1stgen?style=for-the-badge&label=Download&color=2563eb" />
</a>
&nbsp;
<img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-1d4ed8?style=for-the-badge&logo=apple&logoColor=white" />
&nbsp;
<img alt="License MIT" src="https://img.shields.io/badge/License-MIT-3aa55d?style=for-the-badge" />

<br/>
<br/>

</div>

> [!NOTE]
> Focusrite discontinued MixControl years ago. On modern macOS the app still launches but no longer finds the device — so the matrix mixer, routing, and DSP features your hardware actually has are unreachable. If you own a 1st-gen Scarlett and want to use those features again on a modern Mac, this is for you.

<br/>

<div align="center">
  <img src="docs/screenshots/scr-mixcontrol-mixer.png" alt="The mixer: channels of one mix, and the outputs" width="80%" />
</div>

<br/>

## ✨ Features

|     |                                                                                             |
| --- | ------------------------------------------------------------------------------------------- |
| 🎛️  | **Mixer** — 18 channels into up to 8 mixes, each with its own level, pan, mute and solo per channel |
| 🔗  | **Stereo and mono** — link channels into stereo strips with balance and width, split a stereo mix into two mono ones, or play a mix in mono |
| 🧮  | **All mixes** — every channel's level in every mix on one page                              |
| 🔀  | **Routing** — what each output plays, both sides together or apart, and what your DAW records on each input |
| 🕹️  | **18i20 front panel** — its volume knob, Dim and Mute work on the Monitor outputs while the app runs |
| 🔘  | **Hardware switches** — instrument level, pad, high gain, clock source, sample rate         |
| 📊  | **Live meters** with peak hold and clip warning                                             |
| 🏷️  | **Names, colours, pins** — name and colour channels and mixes, hide what you don't use, pin what you use most |
| ↩️  | **Undo** for mixer, routing and output levels                                               |
| 📁  | **Presets and snapshots** — saved in the app, or as `.scmx` files                            |
| 💾  | **Save to interface** — it then starts up with your mix, also without a computer            |
| 🔊  | **Menu bar panel** — a small mixer one click away                                           |
| ⌨️  | **Volume keys** — the Mac's volume keys control the output you choose                       |

<br/>

<div align="center">
  <table>
    <tr>
      <td align="center">
        <img src="docs/screenshots/scr-mixcontrol-routing.png" alt="Routing" width="100%" /><br/>
        <sub><strong>Routing</strong> — outputs and DAW inputs</sub>
      </td>
      <td align="center">
        <img src="docs/screenshots/scr-mixcontrol-all-mixes.png" alt="All mixes" width="100%" /><br/>
        <sub><strong>All mixes</strong> — every level at once</sub>
      </td>
      <td align="center">
        <img src="docs/screenshots/scr-mixcontrol-device.png" alt="Device" width="100%" /><br/>
        <sub><strong>Device</strong> — hardware info, clock, event log</sub>
      </td>
    </tr>
  </table>
</div>

<br/>

## 🎚️ Menu bar panel

The app can add a panel to the macOS menu bar with your pinned channels and the volume, mute and meters of your outputs, so you don't have to open the mixer. I built it because my speakers are on Line 3/4, which has no volume knob on the interface. Turn it on in Settings. The app can also run without a Dock icon and launch at login.

<div align="center">
  <img src="docs/screenshots/scr-mixcontrol-cc.png" alt="Menu bar panel with pinned channels and outputs" width="480" />
</div>

<br/>

## ⌨️ Volume keys

macOS can't change the Scarlett's volume, so the volume keys do nothing while it's your sound output. The app can make them control one output of your choice, with its own volume bar. Turn it on in **Settings → General**. With headphones or the Mac's speakers, the keys work as usual.

If nothing happens, another app may be using the volume keys. In BetterDisplay, turn off "Listen to native audio keys".

<div align="center">
  <img src="docs/screenshots/scr-mixcontrol-volume.png" alt="The volume bar: Monitor of a Scarlett 18i8 at −12 dB" width="340" />
</div>

<br/>

## 📦 Installation

### Download a release _(recommended)_

1. Grab `Scarlett.MixControl.app.zip` from the [**latest release**](https://github.com/MarecekW/scarlett-mixcontrol-1stgen/releases/latest).
2. Unzip and drag `Scarlett MixControl.app` to `/Applications`.
3. **First launch only** — macOS Gatekeeper will block the app (we use ad-hoc codesigning, not a paid Developer ID). One of these will get past it:
   - Open the app, click **Done** on the warning, then go to **System Settings → Privacy & Security** and click **Open Anyway** (macOS won't ask again).
   - Or in Terminal: `xattr -dr com.apple.quarantine "/Applications/Scarlett MixControl.app"`

### Build from source

Requires the Xcode 15 / Swift 5.9+ toolchain.

```sh
git clone https://github.com/MarecekW/scarlett-mixcontrol-1stgen.git
cd scarlett-mixcontrol-1stgen
./scripts/make-app.sh
open "build/Scarlett MixControl.app"
```

For dev iteration without packaging: `swift run scarlett-app`. It only reads from the interface, unless you start it with `SCARLETT_ALLOW_WRITES=1`: it has settings of its own and would replace your real mix. There's also a `scarlett-cli` companion for low-level protocol poking — try `swift run scarlett-cli --help`.

<br/>

## 🎯 Compatibility

| Device                       | Status                                               |
| ---------------------------- | ---------------------------------------------------- |
| **Scarlett 8i6** _(1st gen)_ | ✅ &nbsp; Confirmed on hardware — tested on macOS 14+ |
| **Scarlett 6i6** _(1st gen)_ | ✅ &nbsp; Confirmed by two owners                    |
| **Scarlett 18i6** _(1st gen)_ | ✅ &nbsp; Confirmed by an owner (thanks @drum-computer) |
| **Scarlett 18i8** _(1st gen)_ | ✅ &nbsp; Confirmed on hardware (thanks @Nas3nmann)   |
| **Scarlett 18i20** _(1st gen)_ | ✅ &nbsp; Confirmed on hardware — routing, matrix, meters, output stages, hardware monitor section |
| Scarlett 2i4 _(1st gen)_     | ℹ️ &nbsp; No software mixer — detected and reported; controlled from its front panel |
| Scarlett 16i8 _(1st gen)_    | ⚪ &nbsp; Prototype SKU — no shipping USB ID to detect |
| Scarlett 2nd / 3rd / 4th gen | ❌ &nbsp; Different protocol — won't work            |
| Saffire (FireWire) family    | ❌ &nbsp; Different transport — won't work           |

> Every shipping 1st-gen USB Scarlett is driven with byte tables extracted from the original MixControl binary, and all of them are confirmed on real hardware. Grab a [pre-release](https://github.com/MarecekW/scarlett-mixcontrol-1stgen/releases) and [open an issue](https://github.com/MarecekW/scarlett-mixcontrol-1stgen/issues) if anything's off.

<br/>

## 🛠️ How it works

<details>
<summary><strong>Tech tour (click to expand)</strong></summary>

<br/>

The 1st-gen Scarletts are **USB Audio Class 2.0** devices. macOS's built-in `usbaudiod` claims the audio + MIDI streaming interfaces, but doesn't touch the **audio control interface** (endpoint 0). That's how this app coexists with normal audio playback — every mixer / routing / metering command is a `IOUSBDeviceInterface.DeviceRequest` to endpoint 0, sent through the same USB stack `usbaudiod` is using, without ever issuing `USBDeviceOpen` (which would fail with `kIOReturnExclusiveAccess`).

The protocol itself was reverse-engineered by extracting the per-product signal tables (`_USB14Tracker_IpSigTab`, `_USB14Tracker_OpSigTab`, default routing tables, etc.) directly from the original MixControl 1.10.6 binary, then disassembling key dispatch functions (`MacHWDevice::routeChannel`, `setMonMono`, etc.) to confirm `wValue` / `wIndex` semantics.

**The three routing dimensions:**

| `wIndex` | Purpose                   | UI surface                                 |
| -------- | ------------------------- | ------------------------------------------ |
| `0x3200` | Matrix-mixer input source | Source picker on each matrix channel strip |
| `0x3300` | Physical output routing   | "Outputs" on the Routing page            |
| `0x3400` | USB capture routing       | "DAW inputs" on the Routing page           |

**Firmware quirks worth knowing:**

- The 8i6 and 18i8 always report `00 00` for routing and mixer levels, whatever was set, so the app remembers them itself. The 18i20 reports them correctly.
- The firmware accepts the same source on two matrix channels and silently double-feeds every bus (+6 dB) — contrary to x42's notes; confirmed on the 8i6 and 18i20. The app disconnects any other channel holding a source before assigning it.
- The `setMonitorMono` USB command crashes the firmware when sent from our process, even with byte-perfect parity to MixControl. Probably an undocumented authorization handshake at startup we haven't identified. The app's MONO button folds the mix in the matrix instead.
- The 18i20 has no dedicated "Phones" output, unlike the 8i6/18i6/18i8/6i6. Its front-panel headphone jacks are hardwired analog taps of Line Out 7/8 (Headphone 1) and Line Out 9/10 (Headphone 2) — confirmed by Focusrite's own support docs for the 18i20 across 1st/2nd/3rd gen. The app labels them Phones 1 and Phones 2, and the standard setup routes the first mix to them instead of to Line 3/4.

For full deep-dive, read the commit history — `d175367` (the matrix-mixer breakthrough) and `1294ff7` (feature parity additions) cover most of the protocol reasoning.

</details>

<br/>

## 🤝 Contributing

Every shipping 1st-gen USB Scarlett (8i6, 18i6, 18i8, 18i20, 6i6) now has a `DeviceProfile` with byte tables extracted from MixControl's binary, and all of them are confirmed on real units. Testing still helps, as we don't own every model:

1. Grab a [pre-release](https://github.com/MarecekW/scarlett-mixcontrol-1stgen/releases) and connect your device.
2. Check that inputs/outputs are labelled correctly, faders move the right channels, and meters track the right signals.
3. [Open an issue](https://github.com/MarecekW/scarlett-mixcontrol-1stgen/issues/new) with anything that's wrong.

(There's also a non-shipping "16i8" table in the MixControl binary, but it has no USB product ID in the firmware's device dispatch, so there's no hardware to detect.)

<br/>

## 🙏 Credits

Standing on shoulders:

- [**@Nas3nmann**](https://github.com/Nas3nmann) — Scarlett 18i8 support, the device-profile–driven protocol layer, CI beta releases, and the packaged-build startup fix.
- [**@MagicTreehouseGraphics**](https://github.com/MagicTreehouseGraphics) (Pieter Doms) — much of the groundwork for the v0.3.0 redesign: stereo routing, colours, pins and layout ideas.
- [**@bentaulab**](https://github.com/bentaulab) — the 18i20's front panel controls.
- [**@rogerfoxcroft**](https://github.com/rogerfoxcroft) — mix tabs per stereo pair, link recovery, 2i4 detection, and 18i20 testing.
- [**@moana-kalarize**](https://github.com/moana-kalarize) — the 18i8's pad. [**@fmorrisey**](https://github.com/fmorrisey) — building without Xcode.
- [**@x42** (Robin Gareus)](https://github.com/x42) — original Python reverse-engineering of the Scarlett 18i6 protocol in [`scarlettmixer`](https://github.com/x42/scarlettmixer). Many `wValue` / `wIndex` constants were first documented in his code.
- **Linux kernel** — `sound/usb/mixer_scarlett.c` was an essential cross-reference, even where its 8i6 byte tables turned out to be marked _"untested..."_ (and indeed wrong about S/PDIF and Mix bus bytes).
- [**@geoffreybennett** (Geoffrey Bennett)](https://github.com/geoffreybennett) — author of [`alsa-scarlett-gui`](https://github.com/geoffreybennett/alsa-scarlett-gui), the most thorough open-source Scarlett control panel for Linux.
- **Focusrite** — for shipping a control panel binary on their support site that didn't strip its data tables.

<br/>

## 📜 License

Released under the [MIT](LICENSE) license.

This is an independent community project. It is not affiliated with, endorsed by, or supported by Focusrite Audio Engineering Ltd. "Scarlett", "MixControl", and "Focusrite" are trademarks of their respective owners.

<br/>

<div align="center">
<sub>Built by <a href="https://github.com/MarecekW">@MarecekW</a> · co-authored with Claude</sub>
</div>
