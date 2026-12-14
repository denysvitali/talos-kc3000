#!/usr/bin/env bash
# Run on a trusted Linux amd64 Docker host with a local daemon.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
version=$here/version
assets=$(realpath -e "${1:?Supply the assets directory from build.sh}")
keys=$(realpath -e "${2:?Supply the directory created by keys.sh}")
out=${3:?Supply a new output directory}
extensions=${4:-}
profile=${5:-default}
case $profile in
    default|k2) ;;
    k2-fan) cmp "$here/../profiles/k2-$("$version" talos).lock" "${extensions:?K2 extensions required}" ;;
    *) exit 1 ;;
esac
umask 077
command -v sbverify >/dev/null
(cd "$assets" && sha256sum vmlinuz initramfs.xz | cmp - SHA256SUMS)
openssl x509 -in "$keys/uki-signing-cert.pem" -checkend 0 -noout
openssl pkey -in "$keys/uki-signing-key.pem" -pubout |
    cmp - <(openssl x509 -in "$keys/uki-signing-cert.pem" -noout -pubkey)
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
extra=()
if [[ -n $extensions ]]; then
    while IFS= read -r ref || [[ -n $ref ]]; do
        [[ $ref =~ ^[a-z0-9.-]+(:[0-9]+)?/[a-zA-Z0-9_./:-]+@sha256:[0-9a-f]{64}$ ]] ||
            { echo 'Expected an extension reference pinned by digest' >&2; exit 1; }
        extra+=(--system-extension-image "$ref")
    done < "$extensions"
fi
if [[ $profile == k2-fan ]]; then
    extra+=(--extra-kernel-arg gmktec_m5.enabled=1)
fi
docker run --rm --platform linux/amd64 --user "$(id -u):$(id -g)" \
    "${mounts[@]}" --mount "type=bind,src=$out,dst=/out" \
    "$("$version" imager)" \
    secureboot-installer --arch amd64 \
    --base-installer-image "$("$version" installer_base)" "${extra[@]}"
cd "$out"
archive=installer-amd64-secureboot.tar
# Talos places both boot assets in the last layer of this metal installer.
layer=$(tar -xOf "$archive" manifest.json | jq -er '.[0].Layers[-1]')
for f in vmlinuz.efi systemd-boot.efi; do
    tar -xOf "$archive" "$layer" | tar -xzOf - "usr/install/amd64/$f" > "$f"
    sbverify --cert "$keys/uki-signing-cert.pem" "$f"
done
objcopy -O binary --only-section=.cmdline vmlinuz.efi cmdline.bin
python3 "$here/verify-cmdline.py" "$profile" cmdline.bin
objcopy -O binary --only-section=.linux vmlinuz.efi kernel.bin
cmp "$assets/vmlinuz" kernel.bin
objcopy -O binary --only-section=.pcrpkey vmlinuz.efi pcr-public.pem
openssl pkey -in "$keys/pcr-signing-key.pem" -pubout | cmp - pcr-public.pem
objcopy -O binary --only-section=.pcrsig vmlinuz.efi pcrsig.json
test -s pcrsig.json
if (( ${#extra[@]} == 0 )); then
    # Extensions intentionally rebuild the initramfs.
    objcopy -O binary --only-section=.initrd vmlinuz.efi initrd.bin
    cmp "$assets/initramfs.xz" initrd.bin
fi
sha256sum "$archive" vmlinuz.efi systemd-boot.efi > SHA256SUMS
