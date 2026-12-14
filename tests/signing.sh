#!/usr/bin/env bash
# Check both publication paths without contacting GHCR or using signing credentials.
set -euo pipefail
cd "$(dirname "$0")/.."
mode() {
    SECUREBOOT_ENABLED="$1" SECUREBOOT_VISIBILITY="$2" HAS_EXTENSION_SETTING="$3" \
        scripts/signing-mode.sh
}
[[ $(mode '' '' false) == test ]]
[[ $(mode false public true) == test ]]
[[ $(mode true '' false) == verify ]]
[[ $(mode true '' true) == private ]]
[[ $(mode true private true) == private ]]
[[ $(mode true public true) == public ]]
[[ $(mode true public false) == public ]]
if mode true unknown false 2>/dev/null || mode invalid public false 2>/dev/null; then exit 1; fi
if INSTALLER_VISIBILITY=verify GITHUB_REPOSITORY=Example/Test scripts/ghcr-package.sh image 2>/dev/null; then exit 1; fi

tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
mkdir "$tmp/bin" "$tmp/out"
export RUNNER_TEMP="$tmp" GITHUB_STEP_SUMMARY="$tmp/summary" PATH="$tmp/bin:$PATH"
export GITHUB_REPOSITORY=Example/Test GITHUB_REPOSITORY_ID=42 GITHUB_ACTOR=builder GH_TOKEN=test-only
export INSTALLER_VISIBILITY=private EXPECTED_PACKAGE=installer-private
export GITHUB_SHA=1111111111111111111111111111111111111111 GITHUB_RUN_ID=1 GITHUB_RUN_ATTEMPT=2
export DIGEST
DIGEST=sha256:$(printf '%064d' 1)
cat >"$tmp/bin/curl" <<'SH'
#!/usr/bin/env bash
set -eu
[[ ${!#} == "https://api.github.com/users/example/packages/container/test%2F$EXPECTED_PACKAGE" ]]
[[ $(cat) == 'Authorization: Bearer test-only' ]]
while [[ $1 != -o ]]; do shift; done
echo "$RESPONSE" > "$2"
echo "${STATUS:-200}"
SH
cat >"$tmp/bin/docker" <<'SH'
#!/usr/bin/env bash
set -eu
case "$1" in
    login)
        [[ "$*" == 'login ghcr.io --username builder --password-stdin' && $(cat) == test-only ]]
        touch "$DOCKER_CONFIG/config.json" "$RUNNER_TEMP/login" ;;
    build)
        [[ $4 == ghcr.io/example/test/installer-private:bootstrap-* && $5 == - ]]
        [[ $(cat) == $'FROM scratch\nLABEL purpose="Private installer package reservation"' ]]
        echo "$4" > "$RUNNER_TEMP/scratch" ;;
    push)
        [[ $(cat "$RUNNER_TEMP/scratch") == "$2" ]]
        touch "$RUNNER_TEMP/reserved" ;;
    *) exit 1 ;;
esac
SH
cat >"$tmp/bin/skopeo" <<'SH'
#!/usr/bin/env bash
set -eu
[[ -z ${GH_TOKEN:-} ]]
[[ ${!#} == "docker://ghcr.io/example/test/$EXPECTED_PACKAGE:${PREFIX:-}sha-$GITHUB_SHA-1-2" ]]
if [[ $1 == inspect && $EXPECTED_PACKAGE == installer-secureboot ]]; then
    [[ $2 == --no-creds ]]
else
    [[ $2 == --authfile && -f $3 ]]
fi
case "$1" in
    copy)
        [[ $4 == --digestfile && $6 == "docker-archive:$RUNNER_TEMP/out/installer-amd64-secureboot.tar" ]]
        echo "$DIGEST" > "$5"
        touch "$RUNNER_TEMP/pushed" ;;
    inspect) echo "${REMOTE_DIGEST:-$DIGEST}" ;;
    *) exit 1 ;;
esac
SH
chmod +x "$tmp/bin/"*
fixture() {
    (cd "$tmp/out" && echo fixture > installer-amd64-secureboot.tar &&
        echo "$INSTALLER_VISIBILITY" > visibility &&
        echo "${PROFILE:-default}" > profile &&
        sha256sum installer-amd64-secureboot.tar visibility profile > SHA256SUMS)
}
fixture
publish() { scripts/publish-signed.sh "$tmp/out" >"$tmp/log" 2>&1; }
reject() {
    if publish; then echo 'Invalid package accepted' >&2; exit 1; fi
    test ! -e "$tmp/login"
    test ! -e "$tmp/pushed"
    test ! -e "$GITHUB_STEP_SUMMARY"
}
valid='{"package_type":"container","name":"test/installer-private","owner":{"login":"Example"},"visibility":"private","repository":null}'
export RESPONSE
for invalid in '{"visibility":null}' '{"visibility":"public"}' '{"repository":{"id":7}}' '{"owner":{"login":"other"}}' '{"name":"test/installer"}' '{"package_type":"npm"}'; do
    RESPONSE=$(jq -cn --argjson valid "$valid" --argjson extra "$invalid" '$valid + $extra')
    reject
done
RESPONSE=$valid
STATUS=403 reject
STATUS=404 reject
if GITHUB_ACTIONS=true scripts/ghcr-package.sh bootstrap Example/Test >"$tmp/log" 2>&1; then exit 1; fi
test ! -e "$tmp/reserved"
env -u GITHUB_ACTIONS -u CI scripts/ghcr-package.sh bootstrap Example/Test >"$tmp/log"
test -e "$tmp/reserved"
if REMOTE_DIGEST=sha256:wrong publish; then echo 'Digest mismatch accepted' >&2; exit 1; fi
test -e "$tmp/pushed"
test ! -e "$GITHUB_STEP_SUMMARY"
publish
grep -Fq "ghcr.io/example/test/installer-private@$DIGEST" "$GITHUB_STEP_SUMMARY"
rm "$tmp/login" "$tmp/pushed" "$GITHUB_STEP_SUMMARY"
INSTALLER_VISIBILITY=public
EXPECTED_PACKAGE=installer-secureboot
public='{"package_type":"container","name":"test/installer-secureboot","owner":{"login":"Example"},"visibility":"public","repository":{"id":42}}'
RESPONSE=$public
reject  # A previously signed private installer cannot be redirected.
fixture
RESPONSE=$valid reject
RESPONSE=$(jq -c '.visibility = "private"' <<<"$public") reject
RESPONSE=$(jq -c '.repository = null' <<<"$public") reject
RESPONSE=$(jq -c '.repository.id = 7' <<<"$public") reject
STATUS=403 reject
INSTALLER_VISIBILITY=unknown reject
INSTALLER_VISIBILITY=verify reject
if UKI_SIGNING_KEY=test UKI_SIGNING_CERT=test PCR_SIGNING_KEY=test SYSTEM_EXTENSIONS=custom \
    scripts/ci-sign.sh "$tmp" "$tmp/unused" >"$tmp/log" 2>&1; then exit 1; fi
grep -Fq 'Refusing to include private extensions' "$tmp/log"
STATUS=404 publish
publish
grep -Fq "ghcr.io/example/test/installer-secureboot@$DIGEST" "$GITHUB_STEP_SUMMARY"
PROFILE=k2 fixture
PREFIX=k2- publish
grep -Fq "Tag **k2-sha-$GITHUB_SHA-1-2**" "$GITHUB_STEP_SUMMARY"
PROFILE=k2-fan fixture
PREFIX=k2-fan- publish
grep -Fq "Tag **k2-fan-sha-$GITHUB_SHA-1-2**" "$GITHUB_STEP_SUMMARY"
if grep -q 'test-only' "$tmp/log" "$GITHUB_STEP_SUMMARY"; then exit 1; fi
if compgen -G "$tmp/registry.*" || compgen -G "$tmp/metadata.*"; then exit 1; fi
echo 'Public and private package checks passed'
