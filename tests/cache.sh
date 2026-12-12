#!/usr/bin/env bash
# Exercise invalidation and restore without Docker or a real kernel build.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cp -r scripts versions.yaml patches "$tmp/"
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

# A Talos-only update should preserve the expensive kernel build.
sed -i 's/^talos_commit: .*/talos_commit: changed/' versions.yaml
[[ $(scripts/cache-key.sh kernel) == "$kernel" ]]
[[ $(scripts/cache-key.sh initramfs "$tmp") != "$initramfs" ]]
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
