#!/usr/bin/env bash
# Only the main signing job publishes to this private, repo-linked package.
set -euo pipefail
umask 077
dir=${1:?signed installer directory}
: "${GH_TOKEN:?missing Actions token}"
: "${GITHUB_ACTOR:?missing Actions actor}"
[[ ${GITHUB_REPOSITORY:?} =~ ^[A-Za-z0-9-]+/[A-Za-z0-9._-]+$ ]]
[[ ${GITHUB_REPOSITORY_ID:?} =~ ^[0-9]+$ ]]
[[ ${GITHUB_SHA:?} =~ ^[0-9a-f]{40}$ ]]
[[ ${GITHUB_RUN_ID:?} =~ ^[0-9]+$ && ${GITHUB_RUN_ATTEMPT:?} =~ ^[0-9]+$ ]]
repo=${GITHUB_REPOSITORY,,}
image="ghcr.io/$repo/installer-secureboot"
tag="sha-$GITHUB_SHA-$GITHUB_RUN_ID-$GITHUB_RUN_ATTEMPT"
registry=$(mktemp -d "${RUNNER_TEMP:?}/registry.XXXXXXXX")
trap 'rm -rf -- "$registry"' EXIT
export DOCKER_CONFIG="$registry"
(cd "$dir" && sha256sum --check --status SHA256SUMS)
"$(dirname "$0")/ghcr-package.sh" check
printf '%s' "$GH_TOKEN" | docker login ghcr.io --username "$GITHUB_ACTOR" --password-stdin >/dev/null

unset GH_TOKEN
auth="$registry/config.json"
if ! skopeo copy --authfile "$auth" --digestfile "$registry/digest" \
    "docker-archive:$dir/installer-amd64-secureboot.tar" "docker://$image:$tag" >/dev/null 2>&1; then
    echo '::error::Failed to upload the installer. Check GHCR write access.'
    exit 1
fi
digest=$(cat "$registry/digest")
[[ $digest =~ ^sha256:[a-f0-9]{64}$ ]]
if ! remote=$(skopeo inspect --authfile "$auth" --format '{{.Digest}}' "docker://$image:$tag" 2>/dev/null) ||
    [[ $remote != "$digest" ]]; then
    echo '::error::Could not verify the published installer digest.'
    exit 1
fi
printf 'Verified private Secure Boot installer\n\n**%s@%s**\n\nTag **%s**\n' \
    "$image" "$digest" "$tag" >> "${GITHUB_STEP_SUMMARY:?}"
