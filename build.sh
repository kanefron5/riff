#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
source environment.sh
# Prefer the persistent local signing identity when available.
if [[ -z "${RIFFVELIO_SIGN_IDENTITY:-}" ]]; then
    if security find-identity -v -p codesigning | grep -q '"Riffvelio Code Signing"'; then
        export RIFFVELIO_SIGN_IDENTITY="Riffvelio Code Signing"
    else
        export RIFFVELIO_SIGN_IDENTITY="-"
    fi
fi
if [[ "$RIFFVELIO_SIGN_IDENTITY" != "-" ]]; then
    if [[ -n "${RIFFVELIO_SIGN_KEYCHAIN:-}" ]]; then
        identities="$(security find-identity -p codesigning "$RIFFVELIO_SIGN_KEYCHAIN")"
    else
        identities="$(security find-identity -v -p codesigning)"
    fi
    if ! grep -Fq "$RIFFVELIO_SIGN_IDENTITY" <<< "$identities"; then
        echo "Сертификат подписи не найден." >&2
        exit 1
    fi
fi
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
    if [[ "$mode" == install && ( -e /Applications/Riffvelio.app || -L /Applications/Riffvelio.app ) ]]; then
        echo "Riffvelio уже установлен. Для замены используйте ./build --update." >&2
        exit 1
    fi
    if [[ "$mode" == update && ! -d /Applications/Riffvelio.app && ! -d /Applications/Riff.app ]]; then
        echo "Riffvelio не установлен. Используйте ./build --install." >&2
        exit 1
    fi
fi
mkdir -p .build
stage="$(mktemp -d "$PWD/.build/package.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/Riffvelio.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/Info.plist "$app/Contents/"
cp LICENSE "$app/Contents/Resources/Riffvelio-LICENSE.txt"
cp -R Resources/ru.lproj Resources/en.lproj "$app/Contents/Resources/"
xcrun coremlcompiler compile Sources/Data/Library/AudioModel/Discogs.mlpackage "$app/Contents/Resources"
cp Sources/Data/Library/AudioModel/NOTICE.txt "$app/Contents/Resources/Discogs-NOTICE.txt"
swift build -c release --product Riffvelio
cp "$(swift build -c release --show-bin-path)/Riffvelio" "$app/Contents/MacOS/Riffvelio"
cp -R "$(swift build -c release --show-bin-path)/Riffvelio_SettingsFeature.bundle" "$app/Contents/Resources/"
cp -R "$(swift build -c release --show-bin-path)/Riffvelio_RiffvelioLocalization.bundle" "$app/Contents/Resources/"
cp Resources/Riffvelio.icns "$app/Contents/Resources/Riffvelio.icns"
mkdir -p "$stage/icons"
xcrun actool Resources/RiffvelioIcon.icon --compile "$stage/icons" --platform macosx \
    --minimum-deployment-target 27.0 --app-icon RiffvelioIcon \
    --output-partial-info-plist "$stage/icons/info.plist" --output-format human-readable-text
cp "$stage/icons/Assets.car" "$app/Contents/Resources/"
python3 bundle_audio.py "$app"
if [[ -n "${RIFFVELIO_SIGN_KEYCHAIN:-}" ]]; then
    codesign --force --keychain "$RIFFVELIO_SIGN_KEYCHAIN" --sign "$RIFFVELIO_SIGN_IDENTITY" --timestamp=none "$app"
else
    codesign --force --sign "$RIFFVELIO_SIGN_IDENTITY" --timestamp=none "$app"
fi
codesign --verify --deep --strict --verbose=2 "$app"
if [[ "$mode" != build ]]; then
    /bin/bash Tools/install_app.sh "$mode" "$app" /Applications
    exit 0
fi
if [[ -e "$dest/Riffvelio.app" || -L "$dest/Riffvelio.app" ]]; then
    echo "Путь $dest/Riffvelio.app уже занят. Укажите новую папку для сборки." >&2
    exit 1
fi
mv "$app" "$dest/"
echo "$dest/Riffvelio.app"
