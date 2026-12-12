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
owner=${repo%/*}
package="${repo#*/}/installer-secureboot"
image="ghcr.io/$owner/$package"
tag="sha-$GITHUB_SHA-$GITHUB_RUN_ID-$GITHUB_RUN_ATTEMPT"
registry=$(mktemp -d "${RUNNER_TEMP:?}/registry.XXXXXXXX")
trap 'rm -rf -- "$registry"' EXIT
export DOCKER_CONFIG="$registry"
(cd "$dir" && sha256sum --check --status SHA256SUMS)
printf '%s' "$GH_TOKEN" | docker login ghcr.io --username "$GITHUB_ACTOR" --password-stdin >/dev/null

# Personal namespace. An installation token uses the named owner endpoint.
metadata() {
    printf 'Authorization: Bearer %s\n' "$GH_TOKEN" |
        curl -sS --max-time 15 --header @- -o "$registry/package.json" -w '%{http_code}' \
            "https://api.github.com/users/$owner/packages/container/${package//\//%2F}"
}

status=$(metadata)
if [[ $status == 404 ]]; then
    # GHCR assigns visibility on first push. Send only a harmless scratch
    # image until GitHub confirms the package identity and visibility.
    echo 'Reserving the Secure Boot package with an empty image'
    probe="$image:bootstrap-$GITHUB_RUN_ID-$GITHUB_RUN_ATTEMPT"
    docker build --quiet -t "$probe" - <<DOCKERFILE
FROM scratch
LABEL org.opencontainers.image.source="https://github.com/$GITHUB_REPOSITORY"
DOCKERFILE
    docker push "$probe" >/dev/null
    for delay in 1 2 4 8; do
        sleep "$delay"
        status=$(metadata)
        [[ $status == 404 ]] || break
    done
fi
unset GH_TOKEN
if [[ $status != 200 ]]; then
    echo "::error::GHCR package lookup returned HTTP $status. Signed upload blocked."
    exit 1
fi
if ! jq -e --arg owner "$owner" --arg name "$package" --arg id "$GITHUB_REPOSITORY_ID" '
    .visibility == "private" and .package_type == "container" and
    (.owner.login | ascii_downcase) == $owner and .name == $name and
    (.repository.id | tostring) == $id
' "$registry/package.json" >/dev/null; then
    echo '::error::Expected a private GHCR package owned by this account and linked to this repository.'
    exit 1
fi
echo 'Verified private GHCR package and repository link'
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
