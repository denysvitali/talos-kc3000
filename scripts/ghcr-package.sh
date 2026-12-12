#!/usr/bin/env bash
# Private builds require a package created outside this public workflow.
# Generic builds use a separate package and require explicit public visibility.
set -euo pipefail
umask 077
case ${1:-} in
    bootstrap)
        visibility=private
        if [[ -n ${GITHUB_ACTIONS:-} || -n ${CI:-} ]]; then
            echo 'Reserve the private package from the owner workstation.' >&2
            exit 1
        fi
        repo=${2:?Supply owner/repository}
        ;;
    check|image)
        repo=${GITHUB_REPOSITORY:?}
        visibility=${INSTALLER_VISIBILITY:-private}
        ;;
    *) echo 'Expected bootstrap, check or image' >&2; exit 1 ;;
esac
[[ $repo =~ ^[A-Za-z0-9-]+/[A-Za-z0-9._-]+$ ]]
repo=${repo,,}
owner=${repo%/*}
case $visibility in
    private) package="${repo#*/}/installer-private" ;;
    public) package="${repo#*/}/installer-secureboot" ;;
    *) echo 'Expected private or public installer visibility' >&2; exit 1 ;;
esac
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
if [[ $status == 404 && $visibility == public ]]; then
    # First public push creates the package. The publisher verifies anonymous access.
    echo 'Creating the public package on first push'
    exit 0
elif [[ $status != 200 ]]; then
    echo "::error::GHCR lookup returned HTTP $status. Check private package setup and Manage Actions access."
    exit 1
fi
# Granting Actions access does not require connecting a source repository.
if ! jq -e --arg owner "$owner" --arg name "$package" --arg id "$GITHUB_REPOSITORY_ID" --arg visibility "$visibility" '
    .visibility == $visibility and .package_type == "container" and
    (.owner.login | ascii_downcase) == $owner and .name == $name and
    ((.repository.id | tostring) == $id or ($visibility == "private" and .repository == null))
' "$response" >/dev/null; then
    echo '::error::Unexpected GHCR visibility, owner, package name or repository. Signed upload blocked.'
    exit 1
fi
echo "Verified $visibility GHCR destination"
