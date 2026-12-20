#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
version=2.11.0
checksum=34940e60a4f8a0b1c3bcbb8a6ecc15a0708b55d0b667e9a3bfc732df354bb89e
cache="$root/build/dependencies"
archive="$cache/Sparkle-$version.tar.xz"
mkdir -p "$cache"
if [[ ! -f "$archive" ]]; then
    curl --fail --location --proto '=https' --proto-redir '=https' --retry 2 \
        "https://github.com/sparkle-project/Sparkle/releases/download/$version/Sparkle-$version.tar.xz" \
        --output "$archive.partial"
    mv "$archive.partial" "$archive"
fi
if [[ "$(shasum -a 256 "$archive" | cut -d ' ' -f1)" != "$checksum" ]]; then
    echo "Unexpected Sparkle archive checksum." >&2
    exit 1
fi
destination="$(mktemp -d "$cache/Sparkle.XXXXXXXX")"
tar -xJf "$archive" -C "$destination" Sparkle.framework bin LICENSE
printf '%s\n' "$destination"
