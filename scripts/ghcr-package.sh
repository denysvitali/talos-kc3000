#!/usr/bin/env bash
# GitHub creates new packages with the workflow repository's visibility.
# Bootstrap the package outside Actions. CI can only update a private package.
set -euo pipefail
umask 077
case ${1:-} in
    bootstrap)
        if [[ -n ${GITHUB_ACTIONS:-} || -n ${CI:-} ]]; then
            echo 'Reserve the private package from the owner workstation.' >&2
            exit 1
        fi
        repo=${2:?Supply owner/repository}
        ;;
    check|image)
        repo=${GITHUB_REPOSITORY:?}
        ;;
    *) echo 'Expected bootstrap, check or image' >&2; exit 1 ;;
esac
[[ $repo =~ ^[A-Za-z0-9-]+/[A-Za-z0-9._-]+$ ]]
repo=${repo,,}
owner=${repo%/*}
package="${repo#*/}/installer-private"
image="ghcr.io/$owner/$package"
if [[ $1 == image ]]; then
    echo "$image"
    exit 0
fi

if [[ $1 == bootstrap ]]; then
    # Use Docker's personal login. No checkout, source label or build context.
    tag="bootstrap-$(date +%s)"
    docker build --quiet -t "$image:$tag" - <<'DOCKERFILE'
FROM scratch
LABEL purpose="Private installer package reservation"
DOCKERFILE
    docker push "$image:$tag"
    echo "Confirm Private visibility at https://github.com/users/$owner/packages/container/package/${package//\//%2F}"
    echo "In Package settings, give $repo Write under Manage Actions access."
    exit 0
fi

: "${GH_TOKEN:?missing Actions token}"
[[ ${GITHUB_REPOSITORY_ID:?} =~ ^[0-9]+$ ]]
response=$(mktemp "${RUNNER_TEMP:?}/metadata.XXXXXXXX")
trap 'rm -f -- "$response"' EXIT
status=$(printf 'Authorization: Bearer %s\n' "$GH_TOKEN" |
    curl -sS --max-time 15 --header @- -o "$response" -w '%{http_code}' \
        "https://api.github.com/users/$owner/packages/container/${package//\//%2F}")
if [[ $status != 200 ]]; then
    echo "::error::GHCR lookup returned HTTP $status. Check private package setup and Manage Actions access."
    exit 1
fi
# Granting Actions access does not require connecting a source repository.
if ! jq -e --arg owner "$owner" --arg name "$package" --arg id "$GITHUB_REPOSITORY_ID" '
    .visibility == "private" and .package_type == "container" and
    (.owner.login | ascii_downcase) == $owner and .name == $name and
    (.repository == null or (.repository.id | tostring) == $id)
' "$response" >/dev/null; then
    echo '::error::Unexpected GHCR visibility, owner, package name or repository. Signed upload blocked.'
    exit 1
fi
echo 'Verified private GHCR destination'
