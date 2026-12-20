#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
repository="${SOUNDMIXER_REPOSITORY:-dogaerdemir/SoundMixer}"
if [[ "$#" != 2 || "$1" != --notarize ]]; then
    echo "Usage: $0 --notarize path/to/SoundMixer-X.Y.Z.dmg" >&2
    exit 2
fi
image="$2"
[[ "$repository" =~ ^[a-zA-Z0-9_-]+/[a-zA-Z0-9_.-]+$ ]] || exit 2
[[ -f "$image" && "${image##*/}" =~ ^SoundMixer-([0-9]+\.[0-9]+\.[0-9]+)\.dmg$ ]] || exit 2
version="${BASH_REMATCH[1]}"
directory="$(cd "$(dirname "$image")" && pwd)"
image="$directory/${image##*/}"
codesign --verify --strict "$image"
codesign -dv --verbose=2 "$image" 2>&1 | grep '^Authority=Developer ID Application:' >/dev/null
: "${NOTARY_PROFILE:?Set NOTARY_PROFILE to your notarytool Keychain profile}"
mount="$(mktemp -d)"
hdiutil attach "$image" -readonly -quiet -nobrowse -mountpoint "$mount"
trap 'hdiutil detach -quiet "$mount"; rmdir "$mount"' EXIT
app="$mount/Sound Mixer.app"
codesign --verify --deep --all-architectures --strict "$app"
codesign -dv --verbose=2 "$app" 2>&1 | grep '^Authority=Developer ID Application:' >/dev/null
info="$app/Contents/Info.plist"
[[ "$(plutil -extract CFBundleShortVersionString raw "$info")" == "$version" ]] || exit 1
[[ "$(plutil -extract CFBundleIdentifier raw "$info")" == com.dogaerdemir.SoundMixer ]] || exit 1
cmp "$root/LICENSE" "$app/Contents/Resources/LICENSE"
sparkle=""
if [[ -d "$app/Contents/Frameworks/Sparkle.framework" ]]; then
    account="${SPARKLE_ACCOUNT:-SoundMixer}"
    sparkle="$("$root/script/sparkle.sh")"
    [[ "$(plutil -extract SUFeedURL raw "$info")" == "https://github.com/$repository/releases/latest/download/appcast.xml" ]] || exit 1
    [[ "$(plutil -extract SUPublicEDKey raw "$info")" == "$("$sparkle/bin/generate_keys" --account "$account" -p)" ]] || exit 1
    for flag in SUEnableAutomaticChecks SUAutomaticallyUpdate SUVerifyUpdateBeforeExtraction SURequireSignedFeed SURequireFeedBundleIdentifier; do
        [[ "$(plutil -extract "$flag" raw "$info")" == true ]] || exit 1
    done
    build="$(plutil -extract CFBundleVersion raw "$info")"
else
    echo "A distribution build must include Sparkle." >&2
    exit 1
fi
hdiutil detach -quiet "$mount"
trap - EXIT
rmdir "$mount"
xcrun notarytool submit "$image" --keychain-profile "$NOTARY_PROFILE" --wait --output-format plist > "$directory/notary-result.plist"
[[ "$(plutil -extract status raw "$directory/notary-result.plist")" == Accepted ]] || exit 1
xcrun stapler staple "$image"
xcrun stapler validate "$image"
spctl --assess --type open --context context:primary-signature --verbose "$image"
(cd "$directory" && shasum -a 256 "${image##*/}" > "${image##*/}.sha256")
"$root/script/cask.sh" "$image" > "$directory/sound-mixer.rb"
feed="$(mktemp -d "${TMPDIR:-/tmp}/SoundMixerFeed.XXXXXXXX")"
trap 'find "$feed" -depth -delete' EXIT
cp "$image" "$feed/"
prefix="https://github.com/$repository/releases/download/v$version/"
"$sparkle/bin/generate_appcast" --account "$account" --maximum-deltas 0 --disable-signing-warning --download-url-prefix "$prefix" "$feed"
xml="$feed/appcast.xml"
"$sparkle/bin/sign_update" --account "$account" --verify "$xml"
[[ "$(xmllint --xpath 'string(/rss/channel/*[local-name()="bundleIdentifier"])' "$xml")" == com.dogaerdemir.SoundMixer ]] || exit 1
[[ "$(xmllint --xpath 'string(/rss/channel/item/*[local-name()="version"])' "$xml")" == "$build" ]] || exit 1
[[ "$(xmllint --xpath 'string(/rss/channel/item/enclosure/@url)' "$xml")" == "$prefix${image##*/}" ]] || exit 1
signature="$(xmllint --xpath 'string(/rss/channel/item/enclosure/@*[local-name()="edSignature"])' "$xml")"
[[ -n "$signature" ]] || exit 1
"$sparkle/bin/sign_update" --account "$account" --verify "$image" "$signature"
cp "$xml" "$directory/"
