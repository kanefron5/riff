#!/bin/bash
set -euo pipefail
work="$1"
app="$2"
version="$3"
pid="$4"
message="$5"
quit_message="$6"
parent="$(dirname "$app")"
stage=""
backup=""
cleanup() {
  result=$?
  if [[ $result -ne 0 ]]; then
    if [[ -n "$backup" && -d "$backup" && ! -e "$app" ]]; then
      mv "$backup" "$app" || { echo "Backup preserved at $backup" >&2; exit 1; }
    fi
    if [[ -d "$app" ]]; then open "$app" || true; fi
    /usr/bin/osascript -e 'on run argv' -e 'display alert "Riffvelio" message (item 1 of argv) as warning' -e 'end run' "$message" >/dev/null 2>&1 || true
  fi
  if [[ -n "$stage" && ( -z "$backup" || ! -d "$backup" ) ]]; then rm -rf "$stage"; fi
  rm -rf "$work"
}
trap cleanup EXIT
# Wait for the running application to exit before replacing it.
for ((i=0; i<120; i++)); do
  kill -0 "$pid" 2>/dev/null || break
  sleep 0.5
done
if kill -0 "$pid" 2>/dev/null; then
  message="$quit_message"
  exit 1
fi
stage="$(mktemp -d "$parent/.riffvelio-update.XXXXXX")"
/usr/bin/ditto -x -k "$work/update.zip" "$stage"
candidate="$stage/Riffvelio.app"
[[ -d "$candidate" && ! -L "$candidate" ]]
plist="$candidate/Contents/Info.plist"
[[ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$plist")" == "dev.zabolotskikh.Riffvelio" ]]
[[ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$plist")" == "$version" ]]
/usr/bin/codesign --verify --deep --strict "$candidate"
backup="$stage/previous.app"
mv "$app" "$backup"
mv "$candidate" "$app"
if ! open "$app"; then
  rm -rf "$app"
  mv "$backup" "$app"
  exit 1
fi
rm -rf "$backup"
