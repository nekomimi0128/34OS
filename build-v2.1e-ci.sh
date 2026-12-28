#!/usr/bin/env bash
# Shim: .github/workflows/build-v2.1e.yml still runs "bash build-v2.1e-ci.sh"
# from the repo root, but the script moved to build/ in the repo cleanup
# (393de17). Updating the workflow needs a token with the workflow scope,
# which the current gh token does not have, so this shim forwards to the
# real script. Remove it once the workflow points at build/build-v2.1e-ci.sh.
set -euo pipefail
exec bash "$(dirname "$0")/build/build-v2.1e-ci.sh" "$@"
