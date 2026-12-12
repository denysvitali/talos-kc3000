# Automatic Secure Boot signing

Every push to `main` runs [Build Talos](../.github/workflows/build-talos.yaml).
A fresh GitHub-hosted runner downloads only the unsigned artifact ID from that
run, checks the manifest hash from the build job and verifies both files.
Pull requests, tags and manual builds cannot start the signing job.

* By default, CI signs with temporary test keys, verifies both EFI signatures
  and discards the installer. Never enroll a test certificate.
* When enabled, the `secureboot` job uses your UKI and PCR signing identities
  and publishes the verified installer privately. There is no approval step.
  Missing secrets or failed checks fail the job. There is no fallback to test keys.

No job deploys an installer, changes firmware or reboots a node.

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
apply independently of the job condition. Use environment secrets only.

### 2. Reserve a private GHCR destination

Use an independently managed personal GHCR package with a single-component
name, for example `talos-secureboot`. Keep it **private** and unlinked to
any repository. Do not grant this public repository Actions access to it.
GitHub [warns that forks can gain access](https://docs.github.com/en/packages/learn-github-packages/configuring-a-packages-access-control-and-visibility#ensuring-workflow-access-to-your-package).
The public release job has a separate destination.

For a new package, log in to GHCR as the package owner on a trusted Docker
host. Publish a harmless placeholder once and check visibility and access
under Packages before enabling the workflow.

```bash
account=your-lowercase-github-login
package=talos-secureboot
docker login ghcr.io -u "$account"
docker build -t "ghcr.io/$account/$package:bootstrap" - <<'DOCKERFILE'
FROM scratch
LABEL purpose="private package reservation"
DOCKERFILE
docker push "ghcr.io/$account/$package:bootstrap"
```

Use a dedicated publisher account where possible. The GHCR credential needs
[package read and write permissions](https://docs.github.com/en/packages/working-with-a-github-packages-registry/working-with-the-container-registry#authenticating-to-the-container-registry)
and access to the authenticated user's package metadata. It needs no repository
or delete permission. Keep the node's pull credentials separate.

### 3. Set the secrets and enable once

On your trusted signing workstation, use GitHub CLI with repository admin
access. Review the destination and use the existing, backed-up matching
signing keys. Do not generate a new identity for an existing TPM policy.
Use unencrypted PKCS#1 RSA private keys and a matching PEM certificate.
The two private keys must remain separate. Keep backups on encrypted storage.

```bash
set -euo pipefail
repo=denysvitali/talos-kc3000   # change for your own fork
keys=/encrypted/talos-keys
extensions=/encrypted/extensions.lock
env_args=(--repo "$repo" --env secureboot)
gh secret set UKI_SIGNING_KEY "${env_args[@]}" < "$keys/uki-signing-key.pem"
gh secret set UKI_SIGNING_CERT "${env_args[@]}" < "$keys/uki-signing-cert.pem"
gh secret set PCR_SIGNING_KEY "${env_args[@]}" < "$keys/pcr-signing-key.pem"
gh secret set SYSTEM_EXTENSIONS "${env_args[@]}" < "$extensions"
gh secret set REGISTRY_USERNAME "${env_args[@]}" --body "$account"
gh secret set INSTALLER_PACKAGE "${env_args[@]}" --body "$package"
gh secret set REGISTRY_PASSWORD "${env_args[@]}"   # enter the package token at the prompt
gh variable set SECUREBOOT_ENABLED --repo "$repo" --body true
```

The extension file contains one pullable image reference per line, each ending
in `@sha256:` and its 64 lowercase hex digits. For a deliberately bare
installer, set `SYSTEM_EXTENSIONS` to the literal `none` instead.
Never commit a private lock list. The registry credential is used only by
the publishing step, so the imager must be able to pull the extensions
without it.

`SECUREBOOT_ENABLED` is a **repository variable**. The next successful push
to main automatically signs and publishes. Set it to `false` before rotating
credentials. This switch affects future runs only.

## Find and verify the result

The public run summary contains a tag and digest. The private package name,
certificate, extension list and signed installer stay out of public artifacts
and summaries. The workflow checks package ownership and private visibility
before pushing, then verifies the remote digest. Use the immutable reference
`ghcr.io/<account>/<package>@sha256:<digest>` in your private deployment tooling.

Signing checks the UKI and systemd-boot signatures, embedded kernel and PCR
public key. Without extensions it also compares the embedded initramfs.
Extensions rebuild the initramfs. Test boot, TPM recovery and kernel module
compatibility on disposable hardware before deployment. Secure Boot signing
does not re-sign external kernel modules.
