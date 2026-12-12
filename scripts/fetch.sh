#!/usr/bin/env bash
# Unpack one locked source archive in the current build directory.
set -euo pipefail
repo=${1:?repo}
version=$(dirname "$0")/version
commit=$("$version" "${repo}_commit")
sha=$("$version" "${repo}_sha256")
curl --fail --location --silent --show-error --retry 3 \
    "https://codeload.github.com/siderolabs/$repo/tar.gz/$commit" -o "$repo.tgz"
echo "$sha  $repo.tgz" | sha256sum --check -
mkdir "$repo"
tar -xzf "$repo.tgz" -C "$repo" --strip-components=1
