#!/usr/bin/env bash
# Hash only the inputs used by this amd64 stage. Keep paths runner-independent.
set -euo pipefail
shopt -s inherit_errexit
stage=${1:?kernel or initramfs}
work=${2:-}
cd "$(dirname "$0")/.."
inputs() {
    sha256sum scripts/fetch.sh scripts/version "scripts/$stage.sh"
    case $stage in
        kernel)
            for pin in linux pkgs_commit pkgs_sha256; do scripts/version "$pin"; done
            sha256sum patches/*.patch "profiles/talos-$(scripts/version talos)-amd64.x509"
            ;;
        initramfs)
            for pin in talos talos_commit talos_sha256 pkgs; do scripts/version "$pin"; done
            sha256sum patches/talos/*.patch
            # Recompiling identical inputs can generate a new module signing key.
            sha256sum < "${work:?build directory}/kernel.sha256"
            ;;
        *) exit 1 ;;
    esac
}
digest=$(inputs | sha256sum)
echo "$stage-amd64-${digest%% *}"
