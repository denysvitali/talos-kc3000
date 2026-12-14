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

mkdir -p drivers/hwmon
curl -fsSL --retry 3 "https://raw.githubusercontent.com/gregkh/linux/v$linux/drivers/hwmon/Makefile" -o drivers/hwmon/Makefile
echo '9fead8303da8a3bdd98a0389f30f8a50a6e61a79a8baf6a325021c43b5186b88  drivers/hwmon/Makefile' | sha256sum -c -
patch --fuzz=0 -p1 < "$root/patches/0091-gmktec-m5-hwmon.patch"
sed -n '/^#define M5_/p; /^struct m5_sample {/,/^static umode_t/{ /^static umode_t/!p; }' drivers/hwmon/gmktec_m5.c > sample.inc
cc -I. -Wall -Werror -o fan-test "$root/tests/fan.c"
./fan-test
echo 'M5 fan read-only protocol tests passed'
