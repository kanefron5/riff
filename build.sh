#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
source environment.sh
dest="${1:-}"
if [[ -z "$dest" ]]; then dest="$PWD/dist"; fi
mkdir -p "$dest"
stage="$(mktemp -d "$PWD/.build/package.XXXXXX")"
app="$stage/Riff.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/Info.plist "$app/Contents/"
cp LICENSE "$app/Contents/Resources/Riff-LICENSE.txt"
cp -R Resources/ru.lproj Resources/en.lproj "$app/Contents/Resources/"
xcrun coremlcompiler compile Sources/Data/Library/AudioModel/Discogs.mlpackage "$app/Contents/Resources"
cp Sources/Data/Library/AudioModel/NOTICE.txt "$app/Contents/Resources/Discogs-NOTICE.txt"
swift build -c release --product Riff
cp "$(swift build -c release --show-bin-path)/Riff" "$app/Contents/MacOS/Riff"
cp -R "$(swift build -c release --show-bin-path)/Riff_SettingsFeature.bundle" "$app/Contents/Resources/"
cp -R "$(swift build -c release --show-bin-path)/Riff_RiffLocalization.bundle" "$app/Contents/Resources/"
swift Resources/Icon.swift "$stage/Riff.iconset"
iconutil -c icns "$stage/Riff.iconset" -o "$app/Contents/Resources/Riff.icns"
python3 bundle_audio.py "$app"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --deep --strict --verbose=2 "$app"
if [[ -e "$dest/Riff.app" ]]; then
    echo "Путь $dest/Riff.app уже занят. Укажите новую папку для сборки." >&2
    exit 1
fi
mv "$app" "$dest/"
echo "$dest/Riff.app"
