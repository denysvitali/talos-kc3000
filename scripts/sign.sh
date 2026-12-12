#!/usr/bin/env bash
# Run on a trusted Linux amd64 Docker host with a local daemon.
set -euo pipefail
version=$(dirname "$0")/version
assets=$(realpath -e "${1:?Supply the assets directory from build.sh}")
keys=$(realpath -e "${2:?Supply the directory created by keys.sh}")
out=${3:?Supply a new output directory}
umask 077
command -v sbverify >/dev/null
(cd "$assets" && sha256sum --check SHA256SUMS)
cmp "$keys/uki-signing-cert.cer" <(openssl x509 -in "$keys/uki-signing-cert.pem" -outform DER)
openssl x509 -in "$keys/uki-signing-cert.pem" -noout -fingerprint -sha256
mkdir -m 700 -- "$out"
out=$(realpath "$out")
mounts=()
for f in uki-signing-cert.pem uki-signing-key.pem pcr-signing-key.pem; do
    test -s "$keys/$f"
    mounts+=(--mount "type=bind,src=$keys/$f,dst=/secureboot/$f,readonly")
done
for f in vmlinuz initramfs.xz; do
    mounts+=(--mount "type=bind,src=$assets/$f,dst=/usr/install/amd64/$f,readonly")
done
docker run --rm --platform linux/amd64 --user "$(id -u):$(id -g)" \
    "${mounts[@]}" --mount "type=bind,src=$out,dst=/out" \
    "$("$version" imager)" \
    secureboot-installer --arch amd64 \
    --base-installer-image "$("$version" installer_base)"
cd "$out"
archive=installer-amd64-secureboot.tar
# Talos places both boot assets in the last layer of this metal installer.
layer=$(tar -xOf "$archive" manifest.json | jq -er '.[0].Layers[-1]')
for f in vmlinuz.efi systemd-boot.efi; do
    tar -xOf "$archive" "$layer" | tar -xzOf - "usr/install/amd64/$f" > "$f"
    sbverify --cert "$keys/uki-signing-cert.pem" "$f"
done
objcopy -O binary --only-section=.linux vmlinuz.efi kernel.bin
cmp "$assets/vmlinuz" kernel.bin
sha256sum "$archive" vmlinuz.efi systemd-boot.efi > SHA256SUMS
