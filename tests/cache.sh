#!/usr/bin/env bash
# Exercise invalidation and restore without Docker or a real kernel build.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cp -r scripts versions.yaml profiles patches "$tmp/"
cd "$tmp"

kernel=$(scripts/cache-key.sh kernel)
linux=$(scripts/version linux)
module="kernel/usr/lib/modules/$linux-talos/kernel/drivers/nvme/host/nvme.ko"
mkdir -p kernel/boot "${module%/*}"
echo kernel > kernel/boot/vmlinuz
echo map > kernel/boot/System.map
echo signed > "$module"
sha256sum kernel/boot/{System.map,vmlinuz} "$module" > kernel.sha256
scripts/kernel.sh "$tmp" restore
(cd assets && sha256sum -c SHA256SUMS)
initramfs=$(scripts/cache-key.sh initramfs "$tmp")

# With the full build prerequisites, also exercise a real zstd/cpio/SquashFS
# round trip. Both file hashes must match, and so must the module inside.
if type -P mksquashfs unsquashfs zstd cpio >/dev/null; then
    mksquashfs kernel rootfs.sqsh -quiet -no-progress -processors 1
    echo ./rootfs.sqsh | cpio -o --quiet -H newc | zstd -q -o assets/initramfs.xz
    (cd assets && sha256sum vmlinuz initramfs.xz > SHA256SUMS)
    scripts/initramfs.sh "$tmp" restore
    echo wrong > "$module"
    if scripts/initramfs.sh "$tmp" restore >/dev/null 2>&1; then
        echo "Accepted an initramfs with a mismatched module" >&2
        exit 1
    fi
    echo signed > "$module"
fi

cert="profiles/talos-$(scripts/version talos)-amd64.x509"
cp "$cert" saved
echo change >> "$cert"
[[ $(scripts/cache-key.sh kernel) != "$kernel" ]]
mv saved "$cert"

# A Talos-only patch or update should preserve the expensive kernel build.
echo change >> patches/talos/initramfs-dependencies.patch
[[ $(scripts/cache-key.sh kernel) == "$kernel" ]]
[[ $(scripts/cache-key.sh initramfs "$tmp") != "$initramfs" ]]
initramfs=$(scripts/cache-key.sh initramfs "$tmp")
sed -i 's/^talos_commit: .*/talos_commit: changed/' versions.yaml
[[ $(scripts/cache-key.sh kernel) == "$kernel" ]]
[[ $(scripts/cache-key.sh initramfs "$tmp") != "$initramfs" ]]

# The package archive and patches are kernel inputs.
cp versions.yaml pins
sed -i 's/^pkgs_sha256: .*/pkgs_sha256: changed/' versions.yaml
[[ $(scripts/cache-key.sh kernel) != "$kernel" ]]
mv pins versions.yaml
echo change >> patches/0090-kc3000-no-fua.patch
[[ $(scripts/cache-key.sh kernel) != "$kernel" ]]

# Even with the same inputs, a fresh module signature changes the initramfs key.
initramfs=$(scripts/cache-key.sh initramfs "$tmp")
mv assets previous-assets
echo changed > "$module"
if scripts/kernel.sh "$tmp" restore >/dev/null 2>&1; then
    echo "Accepted modified kernel package" >&2
    exit 1
fi
sha256sum kernel/boot/{System.map,vmlinuz} "$module" > kernel.sha256
[[ $(scripts/cache-key.sh initramfs "$tmp") != "$initramfs" ]]
echo 'Cache checks passed'
