#!/usr/bin/env bash
# Exercise the release gate without contacting GHCR or using real credentials.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
mkdir "$tmp/bin" "$tmp/out"
export RUNNER_TEMP="$tmp" GITHUB_STEP_SUMMARY="$tmp/summary" PATH="$tmp/bin:$PATH"
export REGISTRY_USERNAME=example REGISTRY_PASSWORD=test-only INSTALLER_PACKAGE=private-test
export GITHUB_SHA=1111111111111111111111111111111111111111 GITHUB_RUN_ID=1 GITHUB_RUN_ATTEMPT=2
export DIGEST
DIGEST=sha256:$(printf '%064d' 1)
cat >"$tmp/bin/gh" <<'SH'
#!/usr/bin/env bash
set -eu
[[ $1 == api && $2 == user/packages/container/private-test ]]
echo "$RESPONSE"
SH
cat >"$tmp/bin/skopeo" <<'SH'
#!/usr/bin/env bash
set -eu
case "$1" in
    login) read -r -d '' password || true; [[ $password == test-only ]] ;;
    copy)
        [[ $4 == --digestfile && $7 == "docker://ghcr.io/example/private-test:sha-$GITHUB_SHA-1-2" ]]
        echo "$DIGEST" > "$5"
        touch "$RUNNER_TEMP/pushed" ;;
    inspect) echo "${REMOTE_DIGEST:-$DIGEST}" ;;
    *) exit 1 ;;
esac
SH
chmod +x "$tmp/bin/"*
(cd "$tmp/out" && echo fixture > installer-amd64-secureboot.tar && sha256sum installer-amd64-secureboot.tar > SHA256SUMS)
publish() { scripts/publish-signed.sh "$tmp/out" >/dev/null 2>&1; }
for invalid in '{}' '{"visibility":"public"}' '{"visibility":"private","repository":{"id":42}}' '{"visibility":"private","owner":{"login":"other"}}'; do
    export RESPONSE
    RESPONSE=$(jq -cn --argjson extra "$invalid" '{name:"private-test", owner:{login:"example"}} + $extra')
    if publish; then echo 'Invalid package accepted' >&2; exit 1; fi
    test ! -e "$tmp/pushed"
done
export RESPONSE='{"name":"private-test","owner":{"login":"example"},"visibility":"private","repository":null}'
if REMOTE_DIGEST=sha256:wrong publish; then echo 'Digest mismatch accepted' >&2; exit 1; fi
test -e "$tmp/pushed"
test ! -e "$GITHUB_STEP_SUMMARY"
publish
grep -Fq "$DIGEST" "$GITHUB_STEP_SUMMARY"
if grep -Eq 'private-test|example|test-only' "$GITHUB_STEP_SUMMARY"; then exit 1; fi
echo 'Private package checks passed'
