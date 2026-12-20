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

## Signing for distribution

Review the version and increment the build number for each release. The release script requires the full name of a valid Developer ID Application identity in the login keychain. Set `DEVELOPER_ID_APPLICATION` in the environment. The signing timestamp service requires network access. The release build signs the app and container. It does not upload the DMG to a host.

```sh
./script/package.sh release
```

To request notarization, set `NOTARY_PROFILE` to your own `notarytool` Keychain profile. The following separate, explicit command submits the specified image to Apple. Run it only when ready to transfer that build. For version 1.0.0 use the following path.

```sh
./script/finalize.sh --notarize dist/SoundMixer-1.0.0.dmg
```

After Apple accepts the submission, the script staples and validates the ticket, checks Gatekeeper, updates the checksum, and writes the Homebrew cask. Keep the notarization result plist private. Inspect the mounted app and verify its permissions before publishing. See [Apple’s notarization guide](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution).

## Optional signed updates

For a build with Sparkle, set `SOUNDMIXER_REPOSITORY` to the intended GitHub owner and repository in the form `owner/repository`. The default is `dogaerdemir/SoundMixer`. Set it consistently for packaging and finalization. Forks must use their own repository and signing key.

The optional dependency script verifies the pinned [Sparkle 2.11.0](https://github.com/sparkle-project/Sparkle/releases/tag/2.11.0) archive. Its license is copied into the app when embedded. To create or reuse the project’s signing key in the macOS Keychain, run the first two commands below once. Keep the private key secure across releases. The remaining command builds the Developer ID version with the updater.

```sh
sparkle="$(./script/sparkle.sh)"
"$sparkle/bin/generate_keys" --account SoundMixer
WITH_SPARKLE=1 ./script/package.sh release
```

For an offline signing rehearsal after caching the dependency, local mode also accepts a base64-encoded 32-byte public key in `SPARKLE_PUBLIC_KEY` with `WITH_SPARKLE=1`. No private key is needed to package that local build. Do not publish it.

If using a different Keychain account, set `SPARKLE_ACCOUNT` for all steps. The signed build checks for updates only on request until the user enables automatic checks. The finalization command creates `appcast.xml` with a signed enclosure. Include that file in the latest stable GitHub release at the same time as its DMG. Verify both URLs and test an upgrade from the previous release. See [Sparkle’s publishing guide](https://sparkle-project.org/documentation/publishing/).

## Release files

Use tags of the form `v1.0.0`. Publish the matching source code and license with every binary. Upload the final DMG, its refreshed SHA-256 file, and the appcast if enabled. GitHub generates source archives from the tag. Put the generated `sound-mixer.rb` in your own Homebrew tap under `Casks/` only after its referenced release exists. The cask generator takes its checksum from the final bytes of the image. No script pushes a Git branch, creates a GitHub release or modifies a tap.
