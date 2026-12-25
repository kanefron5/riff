#!/bin/bash
set -euo pipefail

mode="${1:?}"
source_app="${2:?}"
applications="${3:?}"
target="$applications/Riffvelio.app"
previous="$target"
app_id="dev.zabolotskikh.Riffvelio"
if [[ "$mode" == update && ! -e "$target" && -d "$applications/Riff.app" && ! -L "$applications/Riff.app" ]]; then
    previous="$applications/Riff.app"
    app_id="local.riff.desktop"
fi

case "$mode" in
    install)
        if [[ -e "$target" || -L "$target" ]]; then
            echo "Riffvelio уже установлен." >&2
            exit 1
        fi ;;
    update)
        if [[ ! -d "$previous" || -L "$previous" ]]; then
            echo "Установленное приложение не найдено или является ссылкой." >&2
            exit 1
        fi ;;
    *) echo "Неизвестный режим установки." >&2; exit 2 ;;
esac

# Keep the new copy on the destination volume for rename and rollback.
work="$(mktemp -d "$applications/.riffvelio-install.XXXXXX")"
backup="$work/previous.app"
cleanup() {
    if [[ -e "$backup" && ! -e "$previous" && ! -e "$target" ]]; then
        if ! mv "$backup" "$previous"; then
            echo "Не удалось восстановить приложение. Копия сохранена: $backup" >&2
            return
        fi
    fi
    rm -rf "$work"
}
trap cleanup EXIT
ditto "$source_app" "$work/Riffvelio.app"
codesign --verify --deep --strict "$work/Riffvelio.app"

if [[ "$mode" == install ]]; then
    # macOS mv can move a directory into an existing directory.
    if [[ -e "$target" || -L "$target" ]]; then
        echo "Riffvelio уже установлен." >&2
        exit 1
    fi
    mv -n "$work/Riffvelio.app" "$target"
    if [[ -e "$work/Riffvelio.app" ]]; then
        echo "Riffvelio уже установлен." >&2
        exit 1
    fi
else
    running="$(osascript -e "application id \"$app_id\" is running")"
    if [[ "$running" != true && "$running" != false ]]; then
        echo "Не удалось определить состояние Riffvelio." >&2
        exit 1
    fi
    if [[ "$running" == true ]]; then
        osascript -e "tell application id \"$app_id\" to quit"
        stopped=false
        for ((i=0; i<100; i++)); do
            if [[ "$(osascript -e "application id \"$app_id\" is running")" == false ]]; then
                stopped=true
                break
            fi
            sleep 0.1
        done
        if [[ "$stopped" != true ]]; then
            echo "Riffvelio не закрылся. Обновление отменено." >&2
            exit 1
        fi
    fi
    mv "$previous" "$backup"
    mv "$work/Riffvelio.app" "$target"
    if ! open "$target"; then
        mv "$target" "$work/failed.app"
        mv "$backup" "$previous"
        exit 1
    fi
fi
echo "$target"
