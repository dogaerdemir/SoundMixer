<p align="center">
  <img src="images/icon.png" width="96" alt="">
</p>
<h1 align="center">Sound Mixer</h1>
<p align="center">Individual app volumes, audio devices and AirPods controls in your Mac’s menu bar.</p>
<p align="center"><strong>macOS 26+</strong> · Apple silicon and Intel · <a href="README.tr.md">Türkçe</a> · <a href="PRIVACY.md">Privacy</a> · <a href="LICENSE">GPL-3.0-only</a></p>

<p align="center">
  <img src="images/mixer-en.png" width="46%" alt="Sound Mixer with separate sliders for Music, QuickTime Player and Safari, plus output selection">
  &nbsp;
  <img src="images/headphones-en.png" width="46%" alt="Headphone options with Transparency, Fixed Spatial Audio and Conversation Awareness selected">
</p>
<p align="center"><em>Two views of the same panel, shown with sample devices and levels.</em></p>

Keep a video audible while you turn down music or mute a noisy browser. Sound Mixer remembers each app’s level on your Mac. You can switch input and output devices from the same panel.

## Install

[Download Sound Mixer 1.0.1 for Mac](https://github.com/dogaerdemir/SoundMixer/releases/download/v1.0.1/SoundMixer-1.0.1.dmg) · [All releases](https://github.com/dogaerdemir/SoundMixer/releases) · [SHA-256](https://github.com/dogaerdemir/SoundMixer/releases/download/v1.0.1/SoundMixer-1.0.1.dmg.sha256)

Open the disk image, drag **Sound Mixer** to **Applications**, then launch it from there. The same download runs on Apple silicon and Intel Macs with macOS 26 or later. The app and disk image are signed with Developer ID and notarized by Apple. Xcode is only needed to build from source.

## Updates

**Upgrading from 1.0.0?** Quit Sound Mixer and replace the app in Applications with the copy from the new disk image. Version 1.0.0 has no built-in updater, so this first upgrade is manual.

Starting with 1.0.1, the distributed app checks GitHub Releases once a day while running. Sparkle verifies signed updates and can install them automatically. macOS may ask for approval or a relaunch. Right-click the menu bar icon to **Check for Updates…** immediately. Turn off **Install Updates Automatically** to review each update, or turn off **Check for Updates Automatically** to check only on demand.

## Build from source

Use a Mac with macOS 26 or later and Xcode 27.3 or later. Select the full Xcode installation in Xcode’s command line tools settings. The default build uses local signing, requires no Apple developer team and downloads no packages.

1. Download the source archive and extract it, or clone this repository.
2. Open `SoundMixer.xcodeproj`, choose the **SoundMixer** scheme and **My Mac**, then run. You can also use Terminal in the repository root.

```sh
./script/build_and_run.sh
```

For a local Release build without launching the app, run the following command.

```sh
CONFIGURATION=Release ./script/build_and_run.sh --build-only
```

The result is `build/DerivedData/Build/Products/Release/Sound Mixer.app`. Quit any other copy before launching it. For **Launch at Login**, move the app to Applications first. Rebuilding a locally signed app can cause macOS to ask for permissions again.

## Using Sound Mixer

- Click the speaker or headphone icon. The top slider controls the selected output. An app appears when it plays sound and remains visible briefly after playback stops.
- Lower an app’s slider to reduce its volume. Move it fully left to mute or fully right to restore its original level and release its audio tap.
- Select a device under **Output** or **Input** to change the macOS default. A player with its own output setting can keep using that device.
- Right-click the icon for **Launch at Login**, **About Sound Mixer** or **Quit Sound Mixer**. There is no Dock window.

## Permissions and privacy

macOS calls the permission for per-app mixing **System Audio Recording**. Sound Mixer uses [Core Audio taps](https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps) to process samples in memory. It does not save or upload audio. Bluetooth access enables headphone information. Some audio devices can also prompt for input access.

If an app’s volume stays unchanged, check **System Settings → Privacy & Security → Screen & System Audio Recording**, allow system audio for the copy you are running, then quit and reopen Sound Mixer. No screen capture or Accessibility permission is required by the mixer. See [Privacy](PRIVACY.md) for details about local settings and optional updates.

## Compatibility

| Control | When it is available |
| --- | --- |
| App volume | Active apps with a compatible stereo audio tap. Apps sharing an audio process can share one slider. |
| Main volume | Outputs that expose an adjustable volume to macOS. Some external displays and digital outputs have a fixed level. |
| Battery | Connected Bluetooth headphones that report battery levels. Earbud and case readings can appear separately. |
| Listening mode | Supported headphones can expose Off, Transparency, Adaptive and Noise Cancellation. Firmware and device settings affect which changes succeed. |
| Spatial Audio | Compatible playback through supported headphones. Off, Fixed and Head Tracked depend on the current app, content and head tracking settings. |
| Conversation Awareness | A compatible Bluetooth output that exposes the current state and accepts changes. The selected row reflects the device’s reported state. |

Headphone controls are experimental. They use undocumented macOS interfaces. These can change between system releases. Sound Mixer also uses optional system symbols for process attribution and permission status. See the [implementation notes](BUILDING.md#compatibility-boundaries) before distributing a build.

The app uses SwiftUI, AppKit and Core Audio. It creates temporary audio devices for mixing and installs no audio driver. The interface follows the system language in English or Turkish. Hardware and application names come from macOS.

## Distribution and license

[Building a disk image](BUILDING.md) covers local packages, Developer ID signing and signed Sparkle updates. The default source build does not check for updates.

Copyright © 2026 Doğa Erdemir. Sound Mixer is free software under the [GNU General Public License, version 3 only](LICENSE) (`GPL-3.0-only`), without warranty. Apple, Mac, macOS and AirPods are trademarks of Apple Inc. This is an independent project.
