#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
latest=$(curl -fsSL --retry 3 https://api.github.com/repos/siderolabs/talos/releases/latest | jq -er .tag_name)
echo "Latest Talos $latest, pinned $(scripts/version talos)"
review=0
for ref in torvalds/linux/master gregkh/linux/linux-6.18.y; do
    for file in core.c pci.c; do
        curl -fsSL --retry 3 "https://raw.githubusercontent.com/$ref/drivers/nvme/host/$file" -o "$tmp/$file"
    done
    echo "Checking $ref"
    python3 tests/upstream.py "$tmp/core.c" "$tmp/pci.c" || {
        status=$?
        [[ $status == 10 ]] || exit "$status"
        echo "::warning::Possible upstream support in $ref. Review device scope and flush behavior."
        review=1
    }
done
exit "$review"
