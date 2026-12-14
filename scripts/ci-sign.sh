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
case ${INSTALLER_VISIBILITY:-private} in
    public|verify)
        if [[ $SYSTEM_EXTENSIONS != none ]]; then
            echo 'Refusing to include private extensions outside a private build' >&2
            exit 1
        fi ;;
    private) ;;
    *) exit 1 ;;
esac
printf '%s\n' "$UKI_SIGNING_KEY" > "$tmp/uki-signing-key.pem"
printf '%s\n' "$UKI_SIGNING_CERT" > "$tmp/uki-signing-cert.pem"
printf '%s\n' "$PCR_SIGNING_KEY" > "$tmp/pcr-signing-key.pem"
profile=${3:-default}
if [[ ( $profile == k2 || $profile == k2-fan ) && ${INSTALLER_VISIBILITY:-private} == public ]]; then
    cp "$here/../profiles/k2-$("$here/version" talos).lock" "$tmp/extensions.lock"
    test -s "$tmp/extensions.lock"
elif [[ $profile != default ]]; then
    echo "Unsupported installer profile or visibility" >&2
    exit 1
elif [[ $SYSTEM_EXTENSIONS != none ]]; then
    printf '%s\n' "${SYSTEM_EXTENSIONS%$'\n'}" > "$tmp/extensions.lock"
else
    : > "$tmp/extensions.lock"
fi
unset UKI_SIGNING_KEY UKI_SIGNING_CERT PCR_SIGNING_KEY SYSTEM_EXTENSIONS
if [[ $profile == k2 || $profile == k2-fan ]]; then
    /usr/bin/python3 "$here/verify-k2.py" --profile
fi
openssl x509 -in "$tmp/uki-signing-cert.pem" -outform DER -out "$tmp/uki-signing-cert.cer"
"$here/sign.sh" "$assets" "$tmp" "$out" "$tmp/extensions.lock" "$profile"
if [[ $profile == k2 || $profile == k2-fan ]]; then
    objcopy -O binary --only-section=.initrd "$out/vmlinuz.efi" "$tmp/initrd"
    /usr/bin/python3 "$here/verify-k2.py" "$assets" "$tmp/initrd"
fi
printf '%s\n' "$profile" > "$out/profile"
# Bind the verified archive to the same destination used during signing.
printf '%s\n' "${INSTALLER_VISIBILITY:-private}" > "$out/visibility"
(cd "$out" && sha256sum visibility profile >> SHA256SUMS && sha256sum -c SHA256SUMS)
