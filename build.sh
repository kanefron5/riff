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
xcrun coremlcompiler compile Sources/Riff/AudioModel/Discogs.mlpackage "$app/Contents/Resources"
cp Sources/Riff/AudioModel/NOTICE.txt "$app/Contents/Resources/Discogs-NOTICE.txt"
swiftc -swift-version 5 -target arm64-apple-macos27.0 -parse-as-library -O -whole-module-optimization \
  -module-name RiffUI -emit-module -emit-module-path "$stage/RiffUI.swiftmodule" \
  -emit-object Sources/RiffUI/*.swift -o "$stage/RiffUI.o"
swiftc -swift-version 5 -target arm64-apple-macos27.0 -parse-as-library -O -whole-module-optimization \
  -module-name Riff -I "$stage" Sources/Riff/*.swift "$stage/RiffUI.o" -o "$app/Contents/MacOS/Riff"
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
