#!/usr/bin/env bash
# CI (macOS): imports the code-signing identity from SIGNING_P12 (base64 .p12) + SIGNING_P12_PASSWORD
# into a temporary keychain and writes SIGNING_IDENTITY (the certificate's common name) to $GITHUB_ENV.
# Without the secret (forks, first setup) it does nothing and the build stays ad-hoc signed.
# Create the identity once with a self-signed certificate (Keychain Access → Certificate Assistant →
# Create a Certificate, type "Code Signing"), export it as .p12, then:
#   gh secret set SIGNING_P12 < <(base64 -i identity.p12); gh secret set SIGNING_P12_PASSWORD
set -euo pipefail
if [[ -z "${SIGNING_P12:-}" ]]; then
  echo "::warning::SIGNING_P12 is not set; this build is ad-hoc signed and permissions won't survive updates."
  exit 0
fi
KC="$RUNNER_TEMP/signing.keychain-db"
KCPASS="$(openssl rand -hex 16)"
P12="$RUNNER_TEMP/identity.p12"
(umask 077 && printf '%s' "$SIGNING_P12" | base64 --decode > "$P12")
security create-keychain -p "$KCPASS" "$KC"
security set-keychain-settings -lut 21600 "$KC"
security unlock-keychain -p "$KCPASS" "$KC"
security import "$P12" -k "$KC" -P "${SIGNING_P12_PASSWORD:-}" -T /usr/bin/codesign -T /usr/bin/security
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$KCPASS" "$KC" >/dev/null
security list-keychains -d user -s "$KC" $(security list-keychains -d user | tr -d '"')
rm -f "$P12"
NAME="$(security find-identity -p codesigning "$KC" | sed -n 's/.*"\(.*\)".*/\1/p' | head -1)"
[[ -n "$NAME" ]] || { echo "::error::No code-signing identity in SIGNING_P12"; exit 1; }
echo "SIGNING_IDENTITY=$NAME" >> "$GITHUB_ENV"
echo "Signing with \"$NAME\""
