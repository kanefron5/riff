#!/bin/bash
set -euo pipefail

mode="${1:?}"
source_app="${2:?}"
applications="${3:?}"
target="$applications/Riff.app"

case "$mode" in
    install)
        if [[ -e "$target" || -L "$target" ]]; then
            echo "Riff уже установлен." >&2
            exit 1
        fi ;;
    update)
        if [[ ! -d "$target" || -L "$target" ]]; then
            echo "Установленное приложение не найдено или является ссылкой." >&2
            exit 1
        fi ;;
    *) echo "Неизвестный режим установки." >&2; exit 2 ;;
esac

# Keep the new copy on the destination volume for rename and rollback.
work="$(mktemp -d "$applications/.riff-install.XXXXXX")"
backup="$work/previous.app"
cleanup() {
    if [[ -e "$backup" && ! -e "$target" ]]; then
        if ! mv "$backup" "$target"; then
            echo "Не удалось восстановить приложение. Копия сохранена: $backup" >&2
            return
        fi
    fi
    rm -rf "$work"
}
trap cleanup EXIT
ditto "$source_app" "$work/Riff.app"
codesign --verify --deep --strict "$work/Riff.app"

if [[ "$mode" == install ]]; then
    # macOS mv can move a directory into an existing directory.
    if [[ -e "$target" || -L "$target" ]]; then
        echo "Riff уже установлен." >&2
        exit 1
    fi
    mv -n "$work/Riff.app" "$target"
    if [[ -e "$work/Riff.app" ]]; then
        echo "Riff уже установлен." >&2
        exit 1
    fi
else
    running="$(osascript -e 'application id "local.riff.desktop" is running')"
    if [[ "$running" != true && "$running" != false ]]; then
        echo "Не удалось определить состояние Riff." >&2
        exit 1
    fi
    if [[ "$running" == true ]]; then
        osascript -e 'tell application id "local.riff.desktop" to quit'
        stopped=false
        for ((i=0; i<100; i++)); do
            if [[ "$(osascript -e 'application id "local.riff.desktop" is running')" == false ]]; then
                stopped=true
                break
            fi
            sleep 0.1
        done
        if [[ "$stopped" != true ]]; then
            echo "Riff не закрылся. Обновление отменено." >&2
            exit 1
        fi
    fi
    mv "$target" "$backup"
    mv "$work/Riff.app" "$target"
    open "$target"
fi
echo "$target"
