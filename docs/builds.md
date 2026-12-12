# Builds and releases

A repository administrator can apply the recommended [Actions settings](https://docs.github.com/en/rest/actions/permissions)
with `scripts/configure-github.sh` using an authenticated GitHub CLI.
The script targets denysvitali/talos-kc3000. It enables all actions, requires
approval for all external contributors, selects read-only defaults and
disables workflow approval or creation of pull requests.

* **Build kernel** tests pull requests with read access. A manual run
  produces a kernel-only artifact.
* **Build Talos** builds both boot files on every push to main and on manual
  dispatch. After successful pushes, a fresh runner [signs automatically](automatic-signing.md).
  Until configured, it tests signing with disposable keys and discards the result.
  Manual runs only produce unsigned assets.
* **Check upstream** reports the latest Talos release weekly and fails for
  review if a Linux mainline or 6.18 stable quirk entry pairs a KC3000
  identifier with a FUA quirk. This heuristic can miss a differently
  implemented fix. Review the effective Talos kernel before retiring the patch.
* **Release** runs on tags such as `v1.14.7-kc3000.1`. The prefix must match
  [versions.yaml](../versions.yaml). Tag only reviewed, tested commits.
  The workflow publishes unsigned amd64 images using GITHUB_TOKEN and
  creates a GitHub prerelease with attested boot assets and image digests.

## What CI reuses

Kernel and Talos jobs on the same ref share a queue. A running build can finish
and save its outputs before the next job starts. A newer queued job can replace
an older pending one. Pull requests only run the source and cache tests.

| Output | Inputs for an exact Actions cache hit | Checks at restore |
| --- | --- | --- |
| Kernel and signed modules | Linux version, pkgs commit and archive hash, kernel patches and kernel build scripts | Recompute and compare the package file manifest |
| Initramfs | Talos version, commit and archive hash, pkgs version, Talos patches, initramfs build scripts and the actual kernel package manifest | Verify both boot file hashes and compare the embedded NVMe module byte for byte |

The kernel is saved before the initramfs build, so a Talos retry can reuse
it. A fresh module signing key changes the package manifest even when source
inputs stay the same. Only main writes caches. Cache misses fall back to
BuildKit using separate GHCR tags under `kernel-cache` for the kernel
(`amd64`) and initramfs (`initramfs-amd64`). Both exports use `mode=min`
to keep intermediate layers and generated signing keys off the registry.

Look for `Cache hit for` in the Actions logs or `CACHED` in BuildKit output.
If both miss, expect a full build. If a cached file fails verification, remove
the affected entry from Actions → Caches before retrying. Local builds use
the selected Buildx builder's own cache.

The [Talos build patch](../patches/talos/initramfs-dependencies.patch) limits
Go dependency loading to init, machined, version generation, the SquashFS
helper and the SBOM builder. The full upstream workspace also requests
`github.com/ONSdigital/dp-mocking@v0.11.0` through unrelated development
tools. The patch keeps the upstream module manifests, checksums and
`go mod verify`. Recheck the target list when updating Talos.

## Published images and verification

Published names share the prefix `ghcr.io/denysvitali/talos-kc3000/`.
The kernel package contains the kernel and modules. The imager overlays the
amd64 assets on the pinned upstream imager. Use only its amd64 target.
The installer is generated with the upstream installer base and no extensions.
After first publication, make kernel, imager and installer public in package
settings. The separate kernel-cache package can stay private. Keep
the signed `installer-private` package private. The optional public signed
build uses [`installer-secureboot`](using-the-installer.md) and includes no system extensions.

To verify a downloaded release from its asset directory, run

```sh
for file in SHA256SUMS images.txt vmlinuz initramfs.xz; do
    gh attestation verify "$file" --repo denysvitali/talos-kc3000 || exit 1
done
sha256sum -c SHA256SUMS
```

Check that the attestation identifies the expected release workflow and tag.
Pull images using the digest references in images.txt.

For updates, refresh the Talos and pkgs commits and archive hashes together.
Check the pkgs Linux version, refresh tests/driver.sha256 against the matching
stable tag, review the patch and update the imager and installer-base digests.
Run the source tests and repeat the build and boot checks. Runner tools and
transitive upstream build inputs can change between builds.
