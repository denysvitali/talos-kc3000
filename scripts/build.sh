#!/usr/bin/env bash
# No signing keys, privileged containers, registry pushes or node changes.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
work=${1:?Supply a new build directory outside the checkout}
mkdir -m 700 -- "$work"
cd "$work"
work=$PWD
[[ $work != *[[:space:]]* ]] || { echo "Use a path without whitespace" >&2; exit 1; }

fetch() {
    local repo=$1 commit=$2 sha=$3
    curl --fail --location --silent --show-error --retry 3 \
        "https://codeload.github.com/siderolabs/$repo/tar.gz/$commit" -o "$repo.tgz"
    echo "$sha  $repo.tgz" | sha256sum --check -
    mkdir "$repo"
    tar -xzf "$repo.tgz" -C "$repo" --strip-components=1
}
version="$here/version"
linux=$("$version" linux)
fetch pkgs "$("$version" pkgs_commit)" "$("$version" pkgs_sha256)"
grep -Fx "  linux_version: $linux" pkgs/Pkgfile
cp "$here/../patches/0090-kc3000-no-fua.patch" pkgs/kernel/build/patches/

# Only export the final result. Intermediate layers may contain module keys.
cache=()
if [[ -n ${CACHE_REF:-} ]]; then
    cache+=(--cache-from "type=registry,ref=$CACHE_REF")
    if [[ ${WRITE_CACHE:-} == true ]]; then
        cache+=(--cache-to "type=registry,ref=$CACHE_REF,mode=min,ignore-error=true")
    fi
fi
(cd pkgs && docker buildx build --file Pkgfile --target kernel --platform linux/amd64 \
    "${cache[@]}" --build-arg "SOURCE_DATE_EPOCH=$(stat -c %Y Pkgfile)" \
    --build-arg GNU_MIRROR_URL=https://mirrors.kernel.org --output "type=local,dest=$work/kernel" .)
test -s kernel/boot/vmlinuz
if [[ ${2:-talos} == kernel ]]; then
    mkdir assets
    cp kernel/boot/vmlinuz assets/
    (cd assets && sha256sum vmlinuz > SHA256SUMS)
    exit 0
fi

# Preserve the module signatures by using this exact kernel as a named context.
tag=$("$version" talos)
commit=$("$version" talos_commit)
fetch talos "$commit" "$("$version" talos_sha256)"
grep -Fx "PKGS ?= $("$version" pkgs)" talos/Makefile
make -C talos initramfs PLATFORM=linux/amd64 TAG="$tag" ABBREV_TAG="$tag" \
    SHA="${commit:0:8}" BRANCH="release-$(cut -d. -f1,2 <<<"${tag#v}")" CI_RELEASE_TAG= SOURCE_DATE_EPOCH="$(stat -c %Y talos/Makefile)" \
    PKG_KERNEL=kc3000-kernel CI_ARGS="--build-context kc3000-kernel=$work/kernel"
mkdir assets
cp kernel/boot/vmlinuz assets/
cp talos/_out/initramfs-amd64.xz assets/initramfs.xz
cd assets
# Talos 1.14 uses zstd despite the historical .xz filename.
module=usr/lib/modules/$linux-talos/kernel/drivers/nvme/host/nvme.ko
zstd -dc initramfs.xz | cpio -i --quiet --to-stdout rootfs.sqsh > ../rootfs.sqsh
unsquashfs -cat ../rootfs.sqsh "$module" | cmp - "../kernel/$module"
sha256sum vmlinuz initramfs.xz | tee SHA256SUMS
