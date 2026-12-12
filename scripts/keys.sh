#!/usr/bin/env bash
# Run on the signing workstation. Never upload this directory.
set -euo pipefail
umask 077
keys=${1:?Supply a NEW directory outside the checkout on encrypted storage}
command -v openssl >/dev/null
command -v git >/dev/null
mkdir -m 700 -- "$keys"
cd "$keys"
if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    echo 'Refusing to create keys in a Git checkout' >&2
    exit 1
fi
# Talos 1.14.7's file signers parse PKCS#1 RSA keys. Use a dedicated
# self-signed leaf. The default talosctl UKI cert has TLS-only EKUs.
openssl genrsa -traditional -out uki-signing-key.pem 4096
openssl req -new -x509 -sha256 -days 3650 -key uki-signing-key.pem \
    -subj '/CN=Talos KC3000 UKI/' -addext 'basicConstraints=critical,CA:FALSE' \
    -addext 'keyUsage=critical,digitalSignature' -out uki-signing-cert.pem
openssl genrsa -traditional -out pcr-signing-key.pem 2048
openssl x509 -in uki-signing-cert.pem -outform DER -out uki-signing-cert.cer
openssl x509 -in uki-signing-cert.pem -noout -subject -fingerprint -sha256
echo "Public certificate for firmware db append only: $PWD/uki-signing-cert.cer"
