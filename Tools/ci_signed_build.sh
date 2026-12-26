#!/bin/bash
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
: "${RIFFVELIO_SIGN_P12_BASE64:?Missing signing certificate secret}"
: "${RIFFVELIO_SIGN_P12_PASSWORD:?Missing signing password secret}"
destination="${1:?Specify the build directory}"
work="$(mktemp -d "${RUNNER_TEMP:-/tmp}/riffvelio-sign.XXXXXX")"
keychain="$work/signing.keychain-db"
keychain_password="$(openssl rand -hex 32)"
original_keychains=()
while IFS= read -r entry; do
    entry="${entry#*\"}"
    entry="${entry%\"*}"
    [[ -z "$entry" ]] || original_keychains+=("$entry")
done < <(security list-keychains -d user)
cleanup() {
    security list-keychains -d user -s "${original_keychains[@]}" >/dev/null 2>&1 || true
    security delete-keychain "$keychain" >/dev/null 2>&1 || true
    rm -rf "$work"
}
trap cleanup EXIT
printf '%s' "$RIFFVELIO_SIGN_P12_BASE64" | base64 -D > "$work/signing.p12"
/usr/bin/openssl pkcs12 -in "$work/signing.p12" -clcerts -nokeys \
    -passin env:RIFFVELIO_SIGN_P12_PASSWORD -out "$work/cert.pem"
echo "Preparing temporary signing keychain"
security create-keychain -p "$keychain_password" "$keychain"
security unlock-keychain -p "$keychain_password" "$keychain"
security set-keychain-settings -lut 21600 "$keychain"
security import "$work/signing.p12" -k "$keychain" -P "$RIFFVELIO_SIGN_P12_PASSWORD" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$keychain_password" "$keychain" >/dev/null
# codesign can use a self-signed identity without modifying system trust.
RIFFVELIO_SIGN_IDENTITY="$(/usr/bin/openssl x509 -in "$work/cert.pem" -noout -fingerprint -sha1 | cut -d= -f2 | tr -d ':')"
export RIFFVELIO_SIGN_IDENTITY
export RIFFVELIO_SIGN_KEYCHAIN="$keychain"
unset RIFFVELIO_SIGN_P12_BASE64 RIFFVELIO_SIGN_P12_PASSWORD
echo "Building with temporary signing identity"
./build.sh "$destination"
