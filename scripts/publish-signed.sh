#!/usr/bin/env bash
# Only the main signing job publishes verified installers.
set -euo pipefail
umask 077
dir=${1:?signed installer directory}
: "${GH_TOKEN:?missing Actions token}"
: "${GITHUB_ACTOR:?missing Actions actor}"
[[ ${GITHUB_SHA:?} =~ ^[0-9a-f]{40}$ ]]
[[ ${GITHUB_RUN_ID:?} =~ ^[0-9]+$ && ${GITHUB_RUN_ATTEMPT:?} =~ ^[0-9]+$ ]]
package=$(dirname "$0")/ghcr-package.sh
image=$("$package" image)
visibility=${INSTALLER_VISIBILITY:-private}
if [[ $(cat "$dir/visibility") != "$visibility" ]]; then
    echo '::error::Installer visibility changed since signing. Upload blocked.'
    exit 1
fi
tag="sha-$GITHUB_SHA-$GITHUB_RUN_ID-$GITHUB_RUN_ATTEMPT"
profile=$(cat "$dir/profile")
case $profile in
    default) ;;
    k2|k2-fan) [[ $visibility == public ]]; tag="$profile-$tag" ;;
    *) exit 1 ;;
esac
registry=$(mktemp -d "${RUNNER_TEMP:?}/registry.XXXXXXXX")
trap 'rm -rf -- "$registry"' EXIT
export DOCKER_CONFIG="$registry"
(cd "$dir" && sha256sum --check --status SHA256SUMS)
"$package" check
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
access=(--authfile "$auth")
if [[ $visibility == public ]]; then access=(--no-creds); fi
if ! remote=$(skopeo inspect "${access[@]}" --format '{{.Digest}}' "docker://$image:$tag" 2>/dev/null) ||
    [[ $remote != "$digest" ]]; then
    echo '::error::Could not verify the published installer digest.'
    exit 1
fi
printf 'Verified %s Secure Boot installer\n\n**%s@%s**\n\nTag **%s**\n' \
    "$visibility" "$image" "$digest" "$tag" >> "${GITHUB_STEP_SUMMARY:?}"
