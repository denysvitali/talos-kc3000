#!/usr/bin/env bash
# The caller supplies the three PEMs only for this step, never in arguments.
set -euo pipefail
umask 077
here=$(cd "$(dirname "$0")" && pwd)
assets=${1:?unsigned assets directory}
out=${2:?new output directory}
tmp=$(mktemp -d "${RUNNER_TEMP:?}/signing.XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT

: "${UKI_SIGNING_KEY:?missing UKI signing key}"
: "${UKI_SIGNING_CERT:?missing UKI certificate}"
: "${PCR_SIGNING_KEY:?missing PCR signing key}"
: "${SYSTEM_EXTENSIONS:?set to a digest lock list or none}"
printf '%s\n' "$UKI_SIGNING_KEY" > "$tmp/uki-signing-key.pem"
printf '%s\n' "$UKI_SIGNING_CERT" > "$tmp/uki-signing-cert.pem"
printf '%s\n' "$PCR_SIGNING_KEY" > "$tmp/pcr-signing-key.pem"
if [[ $SYSTEM_EXTENSIONS != none ]]; then
    printf '%s\n' "${SYSTEM_EXTENSIONS%$'\n'}" > "$tmp/extensions.lock"
else
    : > "$tmp/extensions.lock"
fi
unset UKI_SIGNING_KEY UKI_SIGNING_CERT PCR_SIGNING_KEY SYSTEM_EXTENSIONS
openssl x509 -in "$tmp/uki-signing-cert.pem" -outform DER -out "$tmp/uki-signing-cert.cer"
"$here/sign.sh" "$assets" "$tmp" "$out" "$tmp/extensions.lock"
(cd "$out" && sha256sum -c SHA256SUMS)
