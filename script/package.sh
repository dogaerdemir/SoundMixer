#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
mode="${1:-local}"
repository="${SOUNDMIXER_REPOSITORY:-dogaerdemir/SoundMixer}"
dist="${DIST_DIR:-$root/dist}"
derived="${DERIVED_DATA_DIR:-$root/build/Package}"
updates="${WITH_SPARKLE:-0}"
account="${SPARKLE_ACCOUNT:-SoundMixer}"
identity=-
stamp=--timestamp=none
suffix=-local
if [[ "$mode" == release ]]; then
    updates=1
    identity="${DEVELOPER_ID_APPLICATION:?Set DEVELOPER_ID_APPLICATION to your full Developer ID Application identity}"
    [[ "$identity" == "Developer ID Application: "* ]] || { echo "Use a Developer ID Application certificate." >&2; exit 2; }
    fingerprint="$(security find-identity -p codesigning -v | awk -F '"' -v name="$identity" '
        $2 == name { split($1, fields, " "); print fields[2] }
    ')"
    [[ "$fingerprint" =~ ^[[:xdigit:]]{40}$ ]] || { echo "Expected exactly one matching Developer ID Application certificate." >&2; exit 2; }
    identity="$fingerprint"
    stamp=--timestamp
    suffix=""
elif [[ "$mode" != local ]]; then
    echo "Usage: $0 [local|release]" >&2
    exit 2
fi
[[ "$repository" =~ ^[a-zA-Z0-9_-]+/[a-zA-Z0-9_.-]+$ && "$updates" =~ ^[01]$ ]] || exit 2
command -v dmgbuild >/dev/null || { echo "Install dmgbuild 1.6.5 in a Python virtual environment." >&2; exit 2; }
mkdir -p "$dist" "$root/build"
staging="$(mktemp -d "${TMPDIR:-/tmp}/SoundMixer.XXXXXXXX")"
cleanup() {
    if [[ -d "$staging/volume" ]]; then
        hdiutil detach -quiet "$staging/volume" 2>/dev/null || rmdir "$staging/volume" || return
    fi
    find "$staging" -depth -delete
}
trap cleanup EXIT
app="$staging/Sound Mixer.app"
settings=(ONLY_ACTIVE_ARCH=NO "ARCHS=arm64 x86_64" CODE_SIGNING_ALLOWED=NO)
if [[ "$updates" == 1 ]]; then
    sparkle="$("$root/script/sparkle.sh")"
    if [[ "$mode" == local && -n "${SPARKLE_PUBLIC_KEY:-}" ]]; then
        key="$SPARKLE_PUBLIC_KEY"
    else
        key="$("$sparkle/bin/generate_keys" --account "$account" -p)"
    fi
    [[ "$key" =~ ^[A-Za-z0-9+/]{43}=$ ]] || { echo "Missing Sparkle public key." >&2; exit 2; }
    settings+=('SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) SOUND_MIXER_SPARKLE'
        "FRAMEWORK_SEARCH_PATHS=\"$sparkle\"" 'OTHER_LDFLAGS=$(inherited) -framework Sparkle')
fi
CONFIGURATION=Release DERIVED_DATA_DIR="$derived" "$root/script/build_and_run.sh" --build-only "${settings[@]}"
ditto --norsrc --noextattr "$derived/Build/Products/Release/Sound Mixer.app" "$app"
info="$app/Contents/Info.plist"
version="$(plutil -extract CFBundleShortVersionString raw "$info")"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 2
name="SoundMixer-$version$suffix"
if [[ -e "$dist/$name.dmg" ]]; then
    echo "Choose an empty DIST_DIR to avoid replacing an existing disk image." >&2
    exit 2
fi
sign() {
    codesign --force --options runtime "$stamp" --sign "$identity" "$@"
}
if [[ "$updates" == 1 ]]; then
    plutil -insert SUFeedURL -string "https://github.com/$repository/releases/latest/download/appcast.xml" "$info"
    plutil -insert SUPublicEDKey -string "$key" "$info"
    plutil -insert SUEnableAutomaticChecks -bool YES "$info"
    plutil -insert SUScheduledCheckInterval -integer 86400 "$info"
    plutil -insert SUAutomaticallyUpdate -bool YES "$info"
    plutil -insert SUVerifyUpdateBeforeExtraction -bool YES "$info"
    plutil -insert SURequireSignedFeed -bool YES "$info"
    plutil -insert SURequireFeedBundleIdentifier -bool YES "$info"
    plutil -insert SUSendProfileInfo -bool NO "$info"
    framework="$app/Contents/Frameworks/Sparkle.framework"
    ditto --norsrc --noextattr "$sparkle/Sparkle.framework" "$framework"
    cp "$sparkle/LICENSE" "$app/Contents/Resources/Sparkle-LICENSE"
    for item in "$framework"/Versions/B/XPCServices/*.xpc "$framework"/Versions/B/Autoupdate "$framework"/Versions/B/Updater.app "$framework"; do
        sign "$item"
    done
fi
sign --entitlements "$root/SoundMixer.entitlements" "$app"
codesign --verify --strict --deep --all-architectures "$app"
architectures="$(lipo -archs "$app/Contents/MacOS/Sound Mixer")"
[[ " $architectures " == *" arm64 "* && " $architectures " == *" x86_64 "* ]] || exit 1
cmp "$root/LICENSE" "$app/Contents/Resources/LICENSE"
dmgbuild -s "$root/script/volume.py" -D "app=$app" "Sound Mixer" "$staging/$name.dmg"
if [[ "$mode" == release ]]; then
    codesign --sign "$identity" --timestamp "$staging/$name.dmg"
    codesign --verify --strict "$staging/$name.dmg"
fi
hdiutil verify "$staging/$name.dmg" >/dev/null
mkdir "$staging/volume"
hdiutil attach "$staging/$name.dmg" -quiet -readonly -nobrowse -mountpoint "$staging/volume"
codesign --verify --deep --strict --all-architectures "$staging/volume/Sound Mixer.app"
[[ "$(readlink "$staging/volume/Applications")" == /Applications ]] || exit 1
cmp "$root/LICENSE" "$staging/volume/Sound Mixer.app/Contents/Resources/LICENSE"
hdiutil detach -quiet "$staging/volume"
rmdir "$staging/volume"
mv "$staging/$name.dmg" "$dist/"
(cd "$dist" && shasum -a 256 "$name.dmg" > "$name.dmg.sha256")
printf '%s\n' "$dist/$name.dmg"
