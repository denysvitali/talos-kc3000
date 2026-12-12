# Automatic Secure Boot signing

Every push to `main` runs [Build Talos](../.github/workflows/build-talos.yaml).
A fresh GitHub-hosted runner downloads only the unsigned artifact ID from that
run, checks the manifest hash from the build job and verifies both files.
Pull requests, tags and manual builds cannot start the signing job.

* By default, CI signs with temporary test keys, verifies both EFI signatures
  and discards the installer. Never enroll a test certificate.
* When enabled, the job in the `secureboot` environment uses your UKI and PCR signing identities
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

Require approval for workflows from all external contributors in Settings →
Actions → General. The pull request job requests only `contents: read`.
Review workflow changes before approving runs. GitHub [warns that forks can
gain access to a private package](https://docs.github.com/en/packages/learn-github-packages/configuring-a-packages-access-control-and-visibility#ensuring-workflow-access-to-your-package)
when a public repository has Actions access. Anyone who can pull the signed
image can inspect its embedded certificates and extensions. For stricter
isolation use [local signing](secure-boot.md).

### 2. Set four environment secrets and enable once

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
gh variable set SECUREBOOT_ENABLED --repo "$repo" --body true
```

The extension file contains one pullable image reference per line, each ending
in `@sha256:` and its 64 lowercase hex digits. For a deliberately bare
installer, set `SYSTEM_EXTENSIONS` to the literal `none` instead.
Never commit a private lock list. The imager must be able to pull extensions
without registry credentials.

`SECUREBOOT_ENABLED` is a **repository variable**. The next successful push
to main automatically signs and publishes. Set it to `false` before rotating
credentials. This switch affects future runs only.

## Private GHCR publication

For a personal account, GitHub Actions supplies a short-lived
[`GITHUB_TOKEN`](https://docs.github.com/en/packages/working-with-a-github-packages-registry/working-with-the-container-registry#authenticating-to-the-container-registry)
with `packages: write` in the signing job. The publisher uses the workflow
actor for login and derives the destination from the repository name.
No registry secrets, personal access token or manual bootstrap are required.

The signed destination is `ghcr.io/<owner>/<repo>/installer-secureboot`.
**Keep it private.** The public release workflow publishes the separate
unsigned `installer` package. During initial setup on a protected main branch
in a non-fork repository, CI reserves the package with an empty bootstrap
image even before signing is enabled. Set `SECUREBOOT_ENABLED=false` to
skip reservation and production signing. Once enabled, CI checks the
package before signing and again immediately before upload. It refuses to upload signed
content unless the container package is private, matches the expected owner
and name, and links to this repository. If GitHub denies the lookup, check
the package's Actions access and repository link. Never change the visibility
of a package containing signed builds to public.

After verifying the remote digest the public run summary shows the image
reference and tag. Certificates, extension lists and signed files stay out
of public logs and artifacts. Use the digest reference in private deployment
tooling. Nodes need their own read access to the private package. The workflow
token expires and cannot be reused by Talos.

Signing checks the UKI and systemd-boot signatures, embedded kernel and PCR
public key. Without extensions it also compares the embedded initramfs.
Extensions rebuild the initramfs. Test boot, TPM recovery and kernel module
compatibility on disposable hardware before deployment. Secure Boot signing
does not re-sign external kernel modules.
