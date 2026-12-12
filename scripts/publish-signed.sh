#!/usr/bin/env bash
# Publish only to an independently managed, private personal GHCR package.
set -euo pipefail
umask 077
dir=${1:?signed installer directory}
: "${REGISTRY_USERNAME:?missing GHCR account}"
: "${REGISTRY_PASSWORD:?missing GHCR credential}"
: "${INSTALLER_PACKAGE:?missing private package name}"
[[ $REGISTRY_USERNAME =~ ^[A-Za-z0-9-]+$ ]]
[[ $INSTALLER_PACKAGE =~ ^[a-z0-9][a-z0-9._-]*$ ]]
[[ ${GITHUB_SHA:?} =~ ^[0-9a-f]{40}$ ]]
[[ ${GITHUB_RUN_ID:?} =~ ^[0-9]+$ && ${GITHUB_RUN_ATTEMPT:?} =~ ^[0-9]+$ ]]
image="ghcr.io/${REGISTRY_USERNAME,,}/$INSTALLER_PACKAGE"
tag="sha-$GITHUB_SHA-$GITHUB_RUN_ID-$GITHUB_RUN_ATTEMPT"
auth=$(mktemp -d "${RUNNER_TEMP:?}/registry.XXXXXXXX")
trap 'rm -rf -- "$auth"' EXIT
(cd "$dir" && sha256sum --check SHA256SUMS)

# Missing packages, API errors and public or repository-linked packages fail closed.
GH_TOKEN="$REGISTRY_PASSWORD" gh api "user/packages/container/$INSTALLER_PACKAGE" |
    jq -e --arg owner "${REGISTRY_USERNAME,,}" --arg name "$INSTALLER_PACKAGE" '
        .visibility == "private" and .repository == null and
        (.owner.login | ascii_downcase) == $owner and .name == $name
    ' >/dev/null
printf '%s' "$REGISTRY_PASSWORD" | skopeo login --authfile "$auth/auth.json" \
    --username "$REGISTRY_USERNAME" --password-stdin ghcr.io
unset REGISTRY_PASSWORD
skopeo copy --authfile "$auth/auth.json" --digestfile "$auth/digest" \
    "docker-archive:$dir/installer-amd64-secureboot.tar" "docker://$image:$tag"
digest=$(cat "$auth/digest")
[[ $digest =~ ^sha256:[a-f0-9]{64}$ ]]
test "$(skopeo inspect --authfile "$auth/auth.json" --format '{{.Digest}}' "docker://$image:$tag")" = "$digest"
# Only the digest and generic tag are public. Keep the package path private.
printf 'Verified private Secure Boot installer\n\nTag **%s**\n\nDigest **%s**\n' \
    "$tag" "$digest" >> "${GITHUB_STEP_SUMMARY:?}"
