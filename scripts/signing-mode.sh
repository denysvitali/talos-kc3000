#!/usr/bin/env bash
# Called by a runner after GitHub has loaded the secureboot environment.
set -euo pipefail
enabled=${SECUREBOOT_ENABLED:-false}
visibility=${SECUREBOOT_VISIBILITY:-}
case ${enabled,,} in
    false) echo test; exit 0 ;;
    true) ;;
    *) echo 'SECUREBOOT_ENABLED must be true or false' >&2; exit 1 ;;
esac
case ${visibility,,} in
    public|private) echo "${visibility,,}" ;;
    '')
        # Preserve existing private setups with an explicit extension selection.
        # Three signing inputs alone are enough to verify, never to publish.
        if [[ ${HAS_EXTENSION_SETTING:-false} == true ]]; then
            echo private
        else
            echo verify
        fi ;;
    *) echo 'SECUREBOOT_VISIBILITY must be public or private' >&2; exit 1 ;;
esac
