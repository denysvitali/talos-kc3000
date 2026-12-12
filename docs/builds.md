# Builds and releases

A repository administrator can apply the recommended [Actions settings](https://docs.github.com/en/rest/actions/permissions)
with `scripts/configure-github.sh` using an authenticated GitHub CLI.
The script targets denysvitali/talos-kc3000. It enables all actions, requires
approval for all external contributors, selects read-only defaults and
disables workflow approval or creation of pull requests.

* **Build kernel** tests pull requests with read access. Selected pushes to
  main and manual runs also compile on GitHub-hosted Ubuntu amd64 runners.
  Check disk and memory logs before planning a full build.
* **Build Talos** runs manually and uploads the unsigned boot pair and hashes.
  Builds on main may write the GHCR kernel cache using the job token. Only
  final layers are exported to avoid publishing intermediate signing material.
* **Check upstream** reports the latest Talos release weekly and fails for
  review if a Linux mainline or 6.18 stable quirk entry pairs a KC3000
  identifier with a FUA quirk. This heuristic can miss a differently
  implemented fix. Review the effective Talos kernel before retiring the patch.
* **Release** runs on tags such as `v1.14.7-kc3000.1`. The prefix must match
  [versions.yaml](../versions.yaml). Tag only reviewed, tested commits.
  The workflow publishes unsigned amd64 images using GITHUB_TOKEN and
  creates a GitHub prerelease with attested boot assets and image digests.

Published names share the prefix `ghcr.io/denysvitali/talos-kc3000/`.
The kernel package contains the kernel and modules. The imager overlays the
amd64 assets on the pinned upstream imager. Use only its amd64 target.
The installer is generated with the upstream installer base and no extensions.
After first publication, make kernel, imager and installer public in package
settings. The separate kernel-cache package can stay private.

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
