# Use the signed Talos installer

This guide covers **Talos v1.14.7, Linux 6.18.65-talos, amd64, UEFI Secure Boot**.
The [public image](https://github.com/denysvitali/talos-kc3000/pkgs/container/talos-kc3000%2Finstaller-secureboot)
is an installer container. Talos pulls it during installation or upgrade.
It requires no registry login. To boot a blank machine, you also need compatible
Secure Boot ISO or PXE media.

## Choose an image

For a system that requires the eight [K2 extensions](k2.md), use the separate
K2 build. The digest below is **generic**.

Use this verified digest from [build 49010224725](https://github.com/denysvitali/talos-kc3000/actions/runs/49010224725).
Keep the same shell open for the examples.

```sh
IMAGE='ghcr.io/denysvitali/talos-kc3000/installer-secureboot@sha256:39117751c256ba2d57ed796ad879ab869b9d6873b8743032033dbc1950f3e7ad'
```

For a newer build, copy the full `installer-secureboot@sha256:…` reference
from a successful [Build Talos](https://github.com/denysvitali/talos-kc3000/actions/workflows/build-talos.yaml)
summary. Check its Talos version and signer again. Skip `bootstrap-*` tags
(empty), the unsigned `installer` package and the unsigned Actions artifact.

## Check compatibility before rebooting

* **Trust.** The firmware must already trust this UKI signing certificate.
  Stock Talos trust alone does not establish that. Compare the certificate
  fingerprint with your independently trusted copy. If it differs, use
  [your own signing keys](secure-boot.md). Do not enroll an unknown key
  just to boot a downloaded image.
* **TPM.** Check your [Secure Boot and disk unlock policy](https://docs.siderolabs.com/talos/v1.14/platform-specific-installations/bare-metal-platforms/secureboot).
  A different PCR signer or a change to the firmware trust store can prevent
  disk unlock. Have a tested recovery method, backups and console access.
* **Extensions.** This image has **no system extensions**. If a node relies
  on an extension for networking, storage or other hardware, stop and
  [build with the required extensions](automatic-signing.md#private-installer-with-optional-extensions).
  External kernel modules must be compatible with this kernel and its module signing policy.

SHA-256 fingerprints for the pinned image

| Object | Fingerprint |
| --- | --- |
| UKI signing certificate (DER) | `52:09:26:04:F4:C2:A3:FE:8E:DD:20:E4:0E:BD:4F:50:6F:1F:3D:60:74:09:0C:7E:7D:FA:C7:AE:CA:83:7F:0B` |
| PCR public key (DER SubjectPublicKeyInfo) | `BB:91:AB:27:60:36:8A:05:02:22:26:D4:EB:8B:19:3C:11:A7:82:44:8C:C7:74:D1:C4:E1:33:79:EF:E7:9C:80` |

To check both EFI files on a workstation, set `UKI_CERT` to the path of
your trusted PEM certificate. This example uses Docker and `sbverify`
from `sbsigntool`. It never starts the installer.

```sh
(
  set -eu
  : "${UKI_CERT:?Set UKI_CERT to your trusted PEM certificate}"
  openssl x509 -in "$UKI_CERT" -noout -sha256 -fingerprint
  docker pull --platform linux/amd64 "$IMAGE"
  dir=$(mktemp -d)
  id=$(docker create --platform linux/amd64 "$IMAGE")
  trap 'docker rm "$id" >/dev/null; rm -rf -- "$dir"' EXIT
  for file in vmlinuz.efi systemd-boot.efi; do
    docker cp "$id:/usr/install/amd64/$file" "$dir/$file"
    sbverify --cert "$UKI_CERT" "$dir/$file"
  done
)
```

## Upgrade an existing node

Start with a disposable worker. Use `talosctl` v1.14.7 with the correct
Talos and Kubernetes contexts. Set `NODE` to one node address. Check its
current version, `secureBoot`, `bootedWithUKI`, PCR fingerprint, extensions
and disks. Confirm it can reach GHCR.

```sh
talosctl -n "${NODE:?Set NODE to one node address}" version
talosctl -n "$NODE" get securitystate -o yaml
talosctl -n "$NODE" get extensions
talosctl -n "$NODE" get disks
```

Follow the [supported upgrade path](https://docs.siderolabs.com/talos/v1.14/configure-your-talos-cluster/lifecycle-management/upgrading-talos).
When workloads can tolerate a drain and reboot, upgrade one node at a time.
`powercycle` goes through firmware so you exercise the Secure Boot chain.

```sh
talosctl upgrade --nodes "${NODE:?}" --image "${IMAGE:?}" --reboot-mode powercycle --wait
```

Run the checks below and wait for workloads and storage to recover before
continuing. A matching version alone cannot distinguish this build from stock Talos.

## Install on a new machine

Boot trusted [Secure Boot media](https://docs.siderolabs.com/talos/v1.14/platform-specific-installations/bare-metal-platforms/secureboot).
Confirm the target disk from maintenance mode. **Installation can erase the
selected disk.** For an existing cluster, use its own machine configuration
and set `installer.image` in its `UnattendedInstallConfig` document to the
full digest reference above. Keep the existing identity and disk selection.

For a **new cluster only**, set `CLUSTER` to the cluster name, `ENDPOINT`
to the Kubernetes API URL and `DISK` to the verified device path.
Generate the configuration in a private directory outside Git.

```sh
talosctl gen config "${CLUSTER:?}" "${ENDPOINT:?}" \
  --install-disk "${DISK:?}" --install-image "${IMAGE:?}"
talosctl validate --config controlplane.yaml --mode metal
talosctl validate --config worker.yaml --mode metal
```

Review the disk selector and installer image. For a machine in maintenance
mode on a trusted provisioning network, set `NODE` to its address and
`CONFIG` to the reviewed configuration for its role. Set `API_FINGERPRINT`
to the maintenance API certificate fingerprint from that machine's console.
This is separate from the two signing fingerprints above.

**Applying the configuration starts installation.**

```sh
talosctl apply-config --nodes "${NODE:?}" --insecure \
  --cert-fingerprint "${API_FINGERPRINT:?}" --file "${CONFIG:?}"
```

Continue with the [Talos bare-metal installation procedure](https://docs.siderolabs.com/talos/v1.14/platform-specific-installations/bare-metal-platforms/iso).
Keep the generated files private.

## Verify the workaround

Set `NODE` to the booted node. Adjust `CTRL` and `NS` to the actual
controller and namespace. Device numbering can change after a reboot.

```sh
CTRL=nvme0
NS=nvme0n1
talosctl -n "${NODE:?}" read /proc/sys/kernel/osrelease
talosctl -n "$NODE" get securitystate -o yaml
talosctl -n "$NODE" read "/sys/class/nvme/$CTRL/device/vendor"
talosctl -n "$NODE" read "/sys/class/nvme/$CTRL/model"
talosctl -n "$NODE" read "/sys/class/nvme/$CTRL/firmware_rev"
talosctl -n "$NODE" read "/sys/class/nvme/$CTRL/quirks"
talosctl -n "$NODE" read "/sys/block/$NS/queue/fua"
talosctl -n "$NODE" read "/sys/block/$NS/queue/write_cache"
```

For this build, expect `6.18.65-talos` and Secure Boot enabled. On vendor
`0x2646`, model `KINGSTON SKC3000D2048G`, firmware `EIFK51.2`, look for
**`no_fua`** in the controller quirks and **`0`** in the namespace's FUA
flag. Write caching can still report `write back`. The quirk leaves cache
reporting intact. Monitor temperatures, write latency and I/O errors under
your normal workload. Physical hardware validation is pending.

## Roll back an upgrade

If the Talos API is reachable and the previous boot entry is still present,
this requests a rollback and reboot.

```sh
talosctl rollback --nodes "${NODE:?}"
```

If firmware rejects the new image or the disk cannot unlock, use the console
to select the previous trusted boot entry or your recovery media. A fresh
install has no previous entry to restore.
