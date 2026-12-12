#!/usr/bin/env bash
# Report package status without exposing the API response. GHCR stores a
# nested repository/image name as one percent-encoded path component.
set -euo pipefail
umask 077
: "${GH_TOKEN:?missing Actions token}"
[[ ${GITHUB_REPOSITORY:?} =~ ^[A-Za-z0-9-]+/[A-Za-z0-9._-]+$ ]]
[[ ${GITHUB_REPOSITORY_ID:?} =~ ^[0-9]+$ ]]
[[ $1 == installer-secureboot || $1 == kernel-cache ]]
repo=${GITHUB_REPOSITORY,,}
owner=${repo%/*}
package="${repo#*/}/$1"
response=$(mktemp "${RUNNER_TEMP:?}/metadata.XXXXXXXX")
trap 'rm -f -- "$response"' EXIT

# A workflow token identifies an installation. Use the named personal account.
status=$(printf 'Authorization: Bearer %s\n' "$GH_TOKEN" |
    curl -sS --max-time 15 --header @- -o "$response" -w '%{http_code}' \
        "https://api.github.com/users/$owner/packages/container/${package//\//%2F}")
if [[ $status != 200 ]]; then
    echo "HTTP $status"
elif jq -e --arg owner "$owner" --arg name "$package" --arg id "$GITHUB_REPOSITORY_ID" '
    .visibility == "private" and .package_type == "container" and
    (.owner.login | ascii_downcase) == $owner and .name == $name and
    (.repository.id | tostring) == $id
' "$response" >/dev/null; then
    echo verified
else
    echo 'unexpected visibility, owner, name or repository'
fi
