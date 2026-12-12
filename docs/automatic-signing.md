# Automatic Secure Boot signing

Every push to `main` runs [Build Talos](../.github/workflows/build-talos.yaml).
A fresh GitHub-hosted runner downloads the unsigned artifact from that run,
checks its manifest hash against the build job and verifies both boot files.
Pull requests, tags and manual builds cannot start production signing.
No job deploys an installer, changes firmware or reboots a node.

## Choose the installer

These are repository variables under Settings → Secrets and variables →
Actions → Variables. Existing private setups keep their original behavior.

| `SECUREBOOT_ENABLED` | `SECUREBOOT_VISIBILITY` | Result on a successful push to main |
| --- | --- | --- |
| Unset or `false` | Any | Sign with disposable keys, verify and discard |
| `true` | `public` | Publish a generic installer to `ghcr.io/<owner>/<repo>/installer-secureboot` |
| `true` | Unset or `private` | Publish to the existing `ghcr.io/<owner>/<repo>/installer-private` package |

**A public image exposes the signing certificate, its identity fields, the
PCR public key and signatures.** Anyone can download the image and verify
the signatures. The [signing script](../scripts/sign.sh) mounts the two
private keys read-only for the imager. The publisher uploads only the
installer archive.

Public builds always use the original boot pair without system extensions.
The job ignores the private `SYSTEM_EXTENSIONS` secret and verifies the
embedded initramfs byte for byte. Use the private option if your systems
require extensions. The separate unsigned release uses the `installer` package.

## One-time owner setup

### 1. Protect the signing path

Protect `main` against unreviewed changes before provisioning secrets. Anyone
who can change code running with the environment can obtain the private keys.
Review changes to workflows, scripts, dependencies and cache writers. Files
are temporary, but the runner and the pinned Talos imager see the private keys.
Use [local signing](secure-boot.md) if that trust model is unsuitable.

In Settings → Environments create `secureboot`. Under Deployment branches and
tags choose **Selected branches and tags**, add a **branch** rule for exactly
`main` and no tag rules. Leave required environment reviewers off for automatic
signing. These [GitHub environment rules](https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments)
apply independently of the job condition. Require approval for workflows
from external contributors. The pull request job requests only `contents: read`.

### 2. Set the three signing secrets

On a trusted signing workstation use GitHub CLI with repository admin access.
Reuse backed-up signing keys for an existing TPM policy. Use two distinct
unencrypted PKCS#1 RSA private keys and the matching UKI certificate in PEM
format. Keep backups on encrypted storage. Skip this step if configured.

```bash
set -euo pipefail
repo=denysvitali/talos-kc3000   # change for your own fork
keys=/encrypted/talos-keys
env_args=(--repo "$repo" --env secureboot)
gh secret set UKI_SIGNING_KEY "${env_args[@]}" < "$keys/uki-signing-key.pem"
gh secret set UKI_SIGNING_CERT "${env_args[@]}" < "$keys/uki-signing-cert.pem"
gh secret set PCR_SIGNING_KEY "${env_args[@]}" < "$keys/pcr-signing-key.pem"
```

### 3. Enable one destination

Both options use the workflow's short-lived `GITHUB_TOKEN` with
`packages: write`. You do not need registry credentials in Actions.
The next successful push to `main` signs and publishes automatically.
Set `SECUREBOOT_ENABLED=false` before changing keys or switching destinations.
Changes affect future runs only. Missing inputs or failed checks stop the job.

#### Public generic installer

Review the certificate's identity fields before enabling public distribution.
The public repository's workflow can [create a public package using its built-in token](https://docs.github.com/en/packages/managing-github-packages-using-github-actions-workflows/publishing-and-installing-a-package-with-github-actions#default-permissions-and-access-settings-for-packages-modified-through-workflows).

```bash
repo=denysvitali/talos-kc3000
gh variable set SECUREBOOT_VISIBILITY --repo "$repo" --body public
gh variable set SECUREBOOT_ENABLED --repo "$repo" --body true
```

CI verifies that an anonymous pull resolves to the published digest.
No private package setup or extension secret is needed for this option.

#### Private installer with optional extensions

For a personal account, reserve `ghcr.io/<owner>/<repo>/installer-private`
once outside Actions using the owner's Docker login. If necessary, sign in
with a [personal GHCR credential with package write access](https://docs.github.com/en/packages/working-with-a-github-packages-registry/working-with-the-container-registry#authenticating-to-the-container-registry).
The helper pushes only an empty scratch image.

```bash
docker login ghcr.io -u denysvitali
scripts/ghcr-package.sh bootstrap denysvitali/talos-kc3000
```

Confirm **Private** visibility at the printed link. Under **Package settings →
Manage Actions access**, add this repository and select **Write**. Keep the
package private. GitHub [warns that forks may gain access](https://docs.github.com/en/packages/learn-github-packages/configuring-a-packages-access-control-and-visibility#ensuring-workflow-access-to-your-package)
when a public repository has Actions access. Review workflow changes before
approving runs. Anyone with pull access can inspect the included extensions.

Supply one pullable image reference per line ending in `@sha256:` and its
64 lowercase hex digits. For a bare installer set `SYSTEM_EXTENSIONS` to
the literal `none`. Never commit the lock list. The imager must be able to
pull extensions without credentials.

```bash
repo=denysvitali/talos-kc3000
gh secret set SYSTEM_EXTENSIONS --repo "$repo" --env secureboot < /encrypted/extensions.lock
gh variable set SECUREBOOT_VISIBILITY --repo "$repo" --body private
gh variable set SECUREBOOT_ENABLED --repo "$repo" --body true
```

CI checks private package ownership and visibility before signing and again
before publication. Nodes need their own read access to the private package.

## Verify the result

The public run summary shows the image reference and tag after remote digest
verification. Use the digest reference in deployment tooling. CI verifies the
UKI and systemd-boot signatures, embedded kernel and PCR public key. Without
extensions it also compares the embedded initramfs. Test boot, TPM recovery
and module compatibility on disposable hardware before deployment.
Secure Boot signing does not re-sign external kernel modules.
