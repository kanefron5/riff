#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
source environment.sh
mode=build
dest=""
if [[ $# -gt 1 ]]; then
    echo "Использование: ./build [--install | --update | папка]" >&2
    exit 2
fi
case "${1:-}" in
    --install) mode=install ;;
    --update) mode=update ;;
    --help|-h)
        echo "Использование: ./build [--install | --update | папка]"
        exit 0 ;;
    -*) echo "Неизвестный аргумент: $1" >&2; exit 2 ;;
    *) dest="${1:-}" ;;
esac
if [[ "$mode" == build ]]; then
    if [[ -z "$dest" ]]; then dest="$PWD/dist"; fi
    mkdir -p "$dest"
else
    if [[ "$mode" == install && ( -e /Applications/Riff.app || -L /Applications/Riff.app ) ]]; then
        echo "Riff уже установлен. Для замены используйте ./build --update." >&2
        exit 1
    fi
    if [[ "$mode" == update && ! -d /Applications/Riff.app ]]; then
        echo "Riff не установлен. Используйте ./build --install." >&2
        exit 1
    fi
fi
mkdir -p .build
stage="$(mktemp -d "$PWD/.build/package.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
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
if [[ "$mode" != build ]]; then
    /bin/bash Tools/install_app.sh "$mode" "$app" /Applications
    exit 0
fi
if [[ -e "$dest/Riff.app" || -L "$dest/Riff.app" ]]; then
    echo "Путь $dest/Riff.app уже занят. Укажите новую папку для сборки." >&2
    exit 1
fi
mv "$app" "$dest/"
echo "$dest/Riff.app"
