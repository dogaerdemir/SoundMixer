# Building Sound Mixer

Use Xcode 27.3 or later. The deployment target is macOS 26. The app target has no third-party dependencies in its default configuration. The code uses macOS 27 menu bar APIs behind availability checks.

## Source builds

The project uses local signing with no development team. If your Mac needs a stable signing identity for audio permissions, choose your own Apple Development team in Xcode or supply build settings on the command line. Keep personal settings and credentials out of version control.

```sh
./script/build_and_run.sh
CONFIGURATION=Release ./script/build_and_run.sh --build-only
```

Run `./script/build_and_run.sh --verify` to launch the Debug build and check the process path. The script only stops earlier copies running from that same build location. Quit a separately installed copy before using a development build.

## Compatibility boundaries

- The mixer uses public Core Audio process taps with private aggregate devices. The tap must provide stereo, interleaved 32-bit floating-point PCM. Multichannel playback can behave differently when an app is being mixed.
- `SoundMixer/Audio/BluetoothHeadphones.swift` uses undocumented Core Audio properties and runtime IOBluetooth selectors. Conversation Awareness loads AVRouting and MediaExperience dynamically. It checks the active output and device identity before writing. There is no Control Center UI automation.
- `AppResolver.swift` optionally queries the responsible process. `AudioPermission.swift` uses a private TCC status check. The operating system controls the permission prompt and access decision.
- Private interfaces are unsupported by Apple and can change without notice. Validate hardware controls on each macOS version you support. The project targets direct distribution outside the Mac App Store.

## Local disk image

Only the packager needs Python and dmgbuild. The following commands create an isolated environment and an ad hoc signed universal DMG for local review.

```sh
python3 -m venv build/packaging
source build/packaging/bin/activate
python -m pip install 'dmgbuild==1.6.5'
./script/package.sh local
```

The default directory is `dist/`. Use an empty `DIST_DIR` for a new build of the same version. Files ending in `-local.dmg` are for local review only. Do not distribute them as trusted desktop downloads. The source archive is built independently with `git archive`.

## Signing and updates

Release packages always include [Sparkle 2.11.0](https://github.com/sparkle-project/Sparkle/releases/tag/2.11.0) and its license. The packaging script checks the framework archive against a pinned SHA-256 digest. Local builds omit the updater unless explicitly packaged with `WITH_SPARKLE=1`.

Set `DEVELOPER_ID_APPLICATION` to the full name of your Developer ID Application signing identity and `NOTARY_PROFILE` to a Keychain profile for the same team. Forks must set their own `SOUNDMIXER_REPOSITORY` in the form `owner/repository` and use their own signing keys. The upstream repository is `dogaerdemir/SoundMixer`. Keep the same variables for packaging and finalization.

### One-time setup

For a new distribution, create an EdDSA signing key in Keychain. If an account already exists, the tool reuses it. The default account is `SoundMixer`. To change it, export `SPARKLE_ACCOUNT` before running these commands.

```sh
sparkle="$(./script/sparkle.sh)"
"$sparkle/bin/generate_keys" --account "${SPARKLE_ACCOUNT:-SoundMixer}"
```

Keep a secure backup of the signing key outside this repository. Reuse the same key for every update. Before changing keys, consult [Sparkle’s documentation](https://sparkle-project.org/documentation/). The app requires a signed feed bound to the bundle identifier. It verifies the update archive before extraction. Keep the Developer ID team and bundle identifier stable.

### Each release

1. Increase both the marketing version and the numeric build number. Use the same values in both configurations. Version 1.0.1 is build 3.
2. Run the packaging command in the Python environment above. Signing contacts Apple’s timestamp service. Use an empty `DIST_DIR` for a rebuild.
3. Run the separate notarization command for the new image when ready to send it to Apple.

```sh
./script/package.sh release
./script/finalize.sh --notarize dist/SoundMixer-1.0.1.dmg
```

The second command waits for acceptance, staples and checks the ticket, refreshes the checksum, generates a Homebrew cask and signs the appcast. It verifies the feed, version, bundle identifier, URL and signed enclosure. Keep the notary result plist private. See [Apple’s notarization guide](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution).

### GitHub Releases

Create a stable release with a tag such as `v1.0.1` on the matching source commit. Attach the final DMG, its `.dmg.sha256` checksum and **appcast.xml** together. Mark that release as latest. The app reads [the latest signed feed](https://github.com/dogaerdemir/SoundMixer/releases/latest/download/appcast.xml) and the feed points to the versioned DMG. Changing the DMG after signing invalidates the enclosure. Skipping the feed in a later release breaks automatic discovery.

Verify the public download against the checksum and the signed feed. Check for updates from the previous Sparkle-enabled version when available. Users on 1.0.0 need one manual install. The generated cask is for a separate tap. No script publishes files or pushes Git branches. See [Sparkle’s publishing guide](https://sparkle-project.org/documentation/publishing/).
