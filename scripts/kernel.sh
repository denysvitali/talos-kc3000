#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
linux=$("$here/version" linux)
cd "${1:?build directory}"
[[ $PWD != *[[:space:]]* ]] || { echo "Use a path without whitespace" >&2; exit 1; }

# Include the whole module set and SBOM in the identity of this build.
manifest() {
    find kernel -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum
}

if [[ ${2:-} == restore ]]; then
    manifest | cmp - kernel.sha256
else
    "$here/fetch.sh" pkgs
    grep -Fx "  linux_version: $linux" pkgs/Pkgfile
    cp "$here/../patches/0090-kc3000-no-fua.patch" pkgs/kernel/build/patches/

    cp "$here/../patches/0091-gmktec-m5-hwmon.patch" pkgs/kernel/build/patches/
    grep -Fx 'CONFIG_HWMON=y' pkgs/kernel/build/config-amd64

    # Trust modules signed by the stock amd64 build alongside our own modules.
    # The pkgs build copies /pkg/certs/* to /src/certs before make.
    cert="talos-$("$here/version" talos)-amd64.x509"
    cp "$here/../profiles/$cert" pkgs/kernel/build/certs/
    config=pkgs/kernel/build/config-amd64
    grep -Fx 'CONFIG_SYSTEM_TRUSTED_KEYS=""' "$config"
    sed -i "s|^CONFIG_SYSTEM_TRUSTED_KEYS=.*|CONFIG_SYSTEM_TRUSTED_KEYS=\"certs/$cert\"|" "$config"

    # Only export the final result. Intermediate layers may contain module keys.
    cache=()
    if [[ -n ${CACHE_REF:-} ]]; then
        cache+=(--cache-from "type=registry,ref=$CACHE_REF")
        if [[ ${WRITE_CACHE:-} == true ]]; then
            cache+=(--cache-to "type=registry,ref=$CACHE_REF,mode=min,ignore-error=true")
        fi
    fi
    dest=$PWD/kernel
    (cd pkgs && docker buildx build --file Pkgfile --target kernel --platform linux/amd64 \
        "${cache[@]}" --build-arg "SOURCE_DATE_EPOCH=$(stat -c %Y Pkgfile)" \
        --build-arg GNU_MIRROR_URL=https://mirrors.kernel.org --output "type=local,dest=$dest" .)
    manifest > kernel.sha256
fi
test -s "kernel/usr/lib/modules/$linux-talos/kernel/drivers/nvme/host/nvme.ko"
test -s kernel/boot/System.map
test -s kernel/boot/vmlinuz
mkdir assets
cp kernel/boot/vmlinuz assets/
(cd assets && sha256sum vmlinuz > SHA256SUMS)
