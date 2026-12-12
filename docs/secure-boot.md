# Sign locally

Verify the [release provenance and checksums](builds.md) first, or use the
assets from a trusted local Talos build. Use a trusted Linux amd64 signing
host with a local Docker daemon, OpenSSL 3, Git, jq, binutils and sbsigntool.
The pinned imager receives read-only access to the private keys during signing.
Keep the key directory outside Git on encrypted storage with a secure backup.
Never upload it to Actions or include it in a build context.

```sh
scripts/keys.sh /encrypted/talos-keys
scripts/sign.sh /var/tmp/kc3000-talos/assets /encrypted/talos-keys /var/tmp/signed
(cd /var/tmp/signed && sha256sum -c SHA256SUMS)
```

Generate keys once. Reuse them for updates. The signing script checks the
certificate, verifies systemd-boot and the unified kernel image with sbverify,
and compares the embedded kernel to the input. Discard output on failure.
The installer archive stays local. Test the boot chain in a disposable UEFI VM
with your own trust configuration before using it on hardware. Preserve your
existing recovery keys and a bootable fallback.
