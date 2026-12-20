#!/bin/bash
set -euo pipefail

image="${1:?Supply the final stapled DMG path}"
repository="${SOUNDMIXER_REPOSITORY:-dogaerdemir/SoundMixer}"
[[ "$repository" =~ ^[a-zA-Z0-9_-]+/[a-zA-Z0-9_.-]+$ ]] || exit 2
if [[ ! -f "$image" || ! "${image##*/}" =~ ^SoundMixer-([0-9]+\.[0-9]+\.[0-9]+)\.dmg$ ]]; then
    echo "Expected SoundMixer-X.Y.Z.dmg" >&2
    exit 2
fi
version="${BASH_REMATCH[1]}"
hash="$(shasum -a 256 "$image" | cut -d ' ' -f1)"
cat <<RUBY
cask "sound-mixer" do
  version "$version"
  sha256 "$hash"

  url "https://github.com/$repository/releases/download/v#{version}/SoundMixer-#{version}.dmg"
  name "Sound Mixer"
  desc "Per-app volume and audio device controls in the menu bar"
  homepage "https://github.com/$repository"

  auto_updates true
  depends_on macos: ">= :tahoe"

  app "Sound Mixer.app"

  uninstall quit: "com.dogaerdemir.SoundMixer"

  zap trash: "~/Library/Preferences/com.dogaerdemir.SoundMixer.plist"
end
RUBY
