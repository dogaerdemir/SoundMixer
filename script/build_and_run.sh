#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
derived="${DERIVED_DATA_DIR:-$root/build/DerivedData}"
configuration="${CONFIGURATION:-Debug}"
mode="${1:-run}"
if (( $# )); then shift; fi
case "$mode" in
    run|--verify|--build-only|--logs|--debug) ;;
    *) echo "Usage: $0 [run|--build-only|--verify|--logs|--debug] [Xcode settings...]" >&2; exit 2 ;;
esac

app="$derived/Build/Products/$configuration/Sound Mixer.app"
executable="$app/Contents/MacOS/Sound Mixer"
if [[ "$mode" != --build-only && -x "$executable" ]]; then
    for pid in $(pgrep -x "Sound Mixer" || true); do
        if [[ "$(ps -p "$pid" -o comm= || true)" == "$executable" ]]; then
            kill -TERM "$pid"
        fi
    done
fi

xcodebuild -quiet -project "$root/SoundMixer.xcodeproj" -scheme SoundMixer \
    -configuration "$configuration" -destination 'generic/platform=macOS' \
    -derivedDataPath "$derived" "$@" build

case "$mode" in
    --build-only) printf '%s\n' "$app"; exit ;;
    --debug) exec xcrun lldb -- "$executable" ;;
esac
/usr/bin/open -n "$app"
if [[ "$mode" == --logs ]]; then
    exec /usr/bin/log stream --info --style compact --predicate 'process == "Sound Mixer"'
elif [[ "$mode" == --verify ]]; then
    sleep 2
    ps -ax -o comm= | grep -Fx "$executable"
fi
