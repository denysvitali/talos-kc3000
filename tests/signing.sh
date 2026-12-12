#!/usr/bin/env bash
# Exercise the private release gate without contacting GHCR or using real credentials.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
mkdir "$tmp/bin" "$tmp/out"
export RUNNER_TEMP="$tmp" GITHUB_STEP_SUMMARY="$tmp/summary" PATH="$tmp/bin:$PATH"
export GITHUB_REPOSITORY=Example/Test GITHUB_REPOSITORY_ID=42 GITHUB_ACTOR=builder GH_TOKEN=test-only
export GITHUB_SHA=1111111111111111111111111111111111111111 GITHUB_RUN_ID=1 GITHUB_RUN_ATTEMPT=2
export DIGEST
DIGEST=sha256:$(printf '%064d' 1)
cat >"$tmp/bin/curl" <<'SH'
#!/usr/bin/env bash
set -eu
[[ ${!#} == 'https://api.github.com/users/example/packages/container/test%2Finstaller-secureboot' ]]
[[ $(cat) == 'Authorization: Bearer test-only' ]]
while [[ $1 != -o ]]; do shift; done
echo "$RESPONSE" > "$2"
if [[ -e $RUNNER_TEMP/reserved ]]; then
    echo "${AFTER_PUSH:-200}"
else
    echo "${STATUS:-200}"
fi
SH
cat >"$tmp/bin/docker" <<'SH'
#!/usr/bin/env bash
set -eu
case "$1" in
    login)
        [[ "$*" == 'login ghcr.io --username builder --password-stdin' && $(cat) == test-only ]]
        touch "$DOCKER_CONFIG/config.json" ;;
    build)
        [[ "$*" == 'build --quiet -t ghcr.io/example/test/installer-secureboot:bootstrap-1-2 -' ]]
        [[ $(cat) == $'FROM scratch\nLABEL org.opencontainers.image.source="https://github.com/Example/Test"' ]]
        touch "$DOCKER_CONFIG/scratch" ;;
    push)
        [[ -e $DOCKER_CONFIG/scratch && $2 == ghcr.io/example/test/installer-secureboot:bootstrap-1-2 ]]
        touch "$RUNNER_TEMP/reserved" ;;
    *) exit 1 ;;
esac
SH
cat >"$tmp/bin/skopeo" <<'SH'
#!/usr/bin/env bash
set -eu
[[ -z ${GH_TOKEN:-} && $2 == --authfile && -f $3 ]]
[[ ${!#} == "docker://ghcr.io/example/test/installer-secureboot:sha-$GITHUB_SHA-1-2" ]]
case "$1" in
    copy)
        [[ $4 == --digestfile && $6 == "docker-archive:$RUNNER_TEMP/out/installer-amd64-secureboot.tar" ]]
        echo "$DIGEST" > "$5"
        touch "$RUNNER_TEMP/pushed" ;;
    inspect) echo "${REMOTE_DIGEST:-$DIGEST}" ;;
    *) exit 1 ;;
esac
SH
printf '#!/usr/bin/env bash\nexit 0\n' > "$tmp/bin/sleep"
chmod +x "$tmp/bin/"*
(cd "$tmp/out" && echo fixture > installer-amd64-secureboot.tar && sha256sum installer-amd64-secureboot.tar > SHA256SUMS)
publish() {
    scripts/ghcr-package.sh reserve >"$tmp/log" 2>&1 &&
        scripts/publish-signed.sh "$tmp/out" >>"$tmp/log" 2>&1
}
reject() {
    if publish; then echo 'Invalid package accepted' >&2; exit 1; fi
    test ! -e "$tmp/pushed"
    test ! -e "$GITHUB_STEP_SUMMARY"
}
valid='{"package_type":"container","name":"test/installer-secureboot","owner":{"login":"Example"},"visibility":"private","repository":{"id":42}}'
export RESPONSE
for invalid in '{"visibility":null}' '{"visibility":"public"}' '{"repository":{"id":7}}' '{"repository":null}' '{"owner":{"login":"other"}}' '{"name":"test/installer"}'; do
    RESPONSE=$(jq -cn --argjson valid "$valid" --argjson extra "$invalid" '$valid + $extra')
    reject
done
RESPONSE=$valid
STATUS=403 reject
if STATUS=404 scripts/publish-signed.sh "$tmp/out" >"$tmp/log" 2>&1; then exit 1; fi
test ! -e "$tmp/pushed"
test ! -e "$tmp/reserved"
STATUS=404 AFTER_PUSH=404 reject
test -e "$tmp/reserved"
rm "$tmp/reserved"
RESPONSE='{"visibility":"public"}' STATUS=404 reject
test -e "$tmp/reserved"
rm "$tmp/reserved"
if REMOTE_DIGEST=sha256:wrong publish; then echo 'Digest mismatch accepted' >&2; exit 1; fi
test -e "$tmp/pushed"
test ! -e "$GITHUB_STEP_SUMMARY"
test ! -e "$tmp/reserved"
STATUS=404 publish
test -e "$tmp/reserved"
grep -Fq "ghcr.io/example/test/installer-secureboot@$DIGEST" "$GITHUB_STEP_SUMMARY"
if grep -q 'test-only' "$tmp/log" "$GITHUB_STEP_SUMMARY"; then exit 1; fi
if compgen -G "$tmp/registry.*" >/dev/null; then exit 1; fi
echo 'Private package checks passed'
