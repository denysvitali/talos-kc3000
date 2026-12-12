#!/usr/bin/env bash
# Local entry point. CI runs the same stages with cache restores between them.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
work=${1:?Supply a new build directory outside the checkout}
mkdir -m 700 -- "$work"
"$here/kernel.sh" "$work"
if [[ ${2:-talos} != kernel ]]; then
    "$here/initramfs.sh" "$work"
fi
