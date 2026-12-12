#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
version="$here/version"
linux=$("$version" linux)
cd "${1:?build directory}"
if [[ ${2:-} == restore ]]; then
    (cd assets && sha256sum vmlinuz initramfs.xz | cmp - SHA256SUMS)
else
    # Use exactly the same kernel and signed modules that passed the first stage.
    tag=$("$version" talos)
    commit=$("$version" talos_commit)
    "$here/fetch.sh" talos
    grep -Fx "PKGS ?= $("$version" pkgs)" talos/Makefile
    # The workspace-wide download includes unrelated developer tools and
    # currently requires a missing transitive dp-mocking archive.
    patch -d talos --fuzz=0 -p1 < "$here/../patches/talos/initramfs-dependencies.patch"
    args=(--build-context "kc3000-kernel=$PWD/kernel")
    if [[ -n ${INITRAMFS_CACHE_REF:-} ]]; then
        args+=("--cache-from=type=registry,ref=$INITRAMFS_CACHE_REF")
        if [[ ${WRITE_CACHE:-} == true ]]; then
            args+=("--cache-to=type=registry,ref=$INITRAMFS_CACHE_REF,mode=min,ignore-error=true")
        fi
    fi
    make -C talos initramfs PLATFORM=linux/amd64 TAG="$tag" ABBREV_TAG="$tag" \
        SHA="${commit:0:8}" BRANCH="release-$(cut -d. -f1,2 <<<"${tag#v}")" CI_RELEASE_TAG= \
        SOURCE_DATE_EPOCH="$(stat -c %Y talos/Makefile)" \
        PKG_KERNEL=kc3000-kernel CI_ARGS="${args[*]}"
    cp talos/_out/initramfs-amd64.xz assets/initramfs.xz
fi
cd assets
# Talos 1.14 uses zstd despite the historical .xz filename.
module=usr/lib/modules/$linux-talos/kernel/drivers/nvme/host/nvme.ko
zstd -dc initramfs.xz | cpio -i --quiet --to-stdout rootfs.sqsh > ../rootfs.sqsh
unsquashfs -cat ../rootfs.sqsh "$module" | cmp - "../kernel/$module"
sha256sum vmlinuz initramfs.xz | tee SHA256SUMS
