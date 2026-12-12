#!/usr/bin/env bash
# Reserve with public metadata only, then recheck immediately before signing output is sent.
set -euo pipefail
umask 077
: "${GH_TOKEN:?missing Actions token}"
[[ $1 == check || $1 == reserve ]]
[[ ${GITHUB_REPOSITORY:?} =~ ^[A-Za-z0-9-]+/[A-Za-z0-9._-]+$ ]]
[[ ${GITHUB_REPOSITORY_ID:?} =~ ^[0-9]+$ ]]
repo=${GITHUB_REPOSITORY,,}
owner=${repo%/*}
package="${repo#*/}/installer-secureboot"
registry=$(mktemp -d "${RUNNER_TEMP:?}/registry.XXXXXXXX")
trap 'rm -rf -- "$registry"' EXIT

# With an installation token use the named account. Encode the nested name
# as a single path component. Never print the response or the token.
metadata() {
    printf 'Authorization: Bearer %s\n' "$GH_TOKEN" |
        curl -sS --max-time 15 --header @- -o "$registry/package.json" -w '%{http_code}' \
            "https://api.github.com/users/$owner/packages/container/${package//\//%2F}"
}

status=$(metadata)
if [[ $status == 404 && $1 == reserve ]]; then
    [[ ${GITHUB_RUN_ID:?} =~ ^[0-9]+$ && ${GITHUB_RUN_ATTEMPT:?} =~ ^[0-9]+$ ]]
    export DOCKER_CONFIG="$registry"
    printf '%s' "$GH_TOKEN" | docker login ghcr.io --username "${GITHUB_ACTOR:?}" --password-stdin >/dev/null
    echo 'Reserving the Secure Boot package with an empty image'
    probe="ghcr.io/$repo/installer-secureboot:bootstrap-$GITHUB_RUN_ID-$GITHUB_RUN_ATTEMPT"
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
if [[ $status != 200 ]]; then
    echo "::error::GHCR package lookup returned HTTP $status. Signed upload blocked."
    exit 1
fi
if ! jq -e --arg owner "$owner" --arg name "$package" --arg id "$GITHUB_REPOSITORY_ID" '
    .package_type == "container" and
    (.owner.login | ascii_downcase) == $owner and .name == $name and
    (.repository.id | tostring) == $id
' "$registry/package.json" >/dev/null; then
    echo '::error::GHCR owner, package name or repository link mismatch. Signed upload blocked.'
    exit 1
fi
if ! jq -e '.visibility == "private"' "$registry/package.json" >/dev/null; then
    echo '::error::The GHCR installer package is not private. Signed upload blocked.'
    exit 1
fi
echo 'Verified private GHCR package and repository link'
