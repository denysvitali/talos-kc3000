#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
linux=$(scripts/version linux)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
mkdir -p drivers/nvme/host
for f in drivers/nvme/host/{core.c,nvme.h}; do
    curl -fsSL --retry 3 "https://raw.githubusercontent.com/gregkh/linux/v$linux/$f" -o "$f"
done
sha256sum -c "$root/tests/driver.sha256"
patch --fuzz=0 -p1 < "$root/patches/0090-kc3000-no-fua.patch"
python3 "$root/tests/test-patch.py" .
if python3 "$root/tests/upstream.py" drivers/nvme/host/core.c; then
    echo "Upstream check missed the applied patch" >&2
    exit 1
else
    test "$?" = 10
fi
