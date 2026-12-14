# talos-kc3000

Experimental amd64 Talos Linux builds for a [reported Kingston KC3000 thermal issue](https://lore-kernel.gnuweeb.org/linux-nvme/20261203-nvme-kc3000-nofua-v1-1-6639a5aadcf1%40gmx.net/).
The current target is Talos v1.14.7 with Linux 6.18.65. Hardware validation is pending.

The workaround requires **all three** identifiers reported by the NVMe controller.

| Vendor | Model | Firmware |
| --- | --- | --- |
| `0x2646` | `KINGSTON SKC3000D2048G` | `EIFK51.2` |

The [patch](patches/0090-kc3000-no-fua.patch) adapts [Linux's no-FUA quirk](https://github.com/torvalds/linux/commit/f4ae106069982da3e36293d8e627cb9a540034a0).
On matching drives the driver stops advertising native Force Unit Access
while preserving volatile write-cache reporting. The block layer can then
[issue a flush after the write](https://docs.kernel.org/block/writeback_cache_control.html).
This may increase synchronous write latency. Keep barriers, flushes, cooling
and thermal protection enabled. The build does not change drive firmware.

## Use the signed installer

The [public Secure Boot installer](https://github.com/denysvitali/talos-kc3000/pkgs/container/talos-kc3000%2Finstaller-secureboot)
is available for amd64 without a registry login. It includes no system
extensions at the original digest. Your firmware must trust its signing certificate.

Public CI now also builds a [K2 variant](docs/k2.md) with eight official
extensions under a separate `k2-sha-…` tag. Use its own verified digest.
A separate [M5 PLUS fan monitoring trial](docs/m5-fan.md) uses `k2-fan-sha-…`.

[Follow the Talos installation and upgrade guide](docs/using-the-installer.md)
for a verified image digest, compatibility checks, rollback and how to
confirm `no_fua` on the drive. The `bootstrap-*` tag is an empty placeholder.

## Test and build

Use a Linux amd64 host with Bash, Make, curl, jq, patch, OpenSSL 3, Python 3 and a C compiler.
`make test` checks hashes, applies the patch to upstream driver files and
compiles the matching and cache logic. No NVMe hardware is required.

Full builds also need Docker Buildx with a docker-container builder, zstd,
cpio and squashfs-tools. Give each build a new directory.

```sh
make test
make kernel WORK=/var/tmp/kc3000-kernel
make talos WORK=/var/tmp/kc3000-talos
(cd /var/tmp/kc3000-talos/assets && sha256sum -c SHA256SUMS)
```

Use the kernel and initramfs from **one Talos build**. Each kernel build
can generate a new module signing key. The build compares the NVMe module in
the initramfs with the kernel output. External modules may require rebuilding.
Test on disposable hardware with a known-good recovery path before deployment.

Pushes to main run a full build and a Secure Boot signing test. Configure
[automatic signing](docs/automatic-signing.md) once to publish verified
installers to GHCR with the built-in GitHub Actions token. Choose the public
generic and K2 builds or a private build with custom extensions. Deployment stays manual.

See also [builds and releases](docs/builds.md) and [local Secure Boot signing](docs/secure-boot.md).

Licensed under [GPL-2.0-only](LICENSE). Upstream components retain their own licenses.
