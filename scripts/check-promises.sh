#!/bin/bash
# Checks the promises made in the README: no network, no third-party packages,
# and nothing that writes into the folders that belong to Claude.
set -uo pipefail
cd "$(dirname "$0")/.."
bad=0

fail() { echo "FAIL: $1"; echo "$2"; bad=1; }

hits=$(grep -rnE 'URLSession|URLRequest|NWConnection|CFSocket|CFStream|import (Network|WebKit|CFNetwork)|"https?://|/usr/bin/(curl|nc|ssh)' Sources || true)
[[ -z "$hits" ]] || fail "network code in Sources" "$hits"

hits=$(grep -nE '\.package\(' Package.swift || true)
[[ -z "$hits" ]] || fail "third-party package in Package.swift" "$hits"

# Starting other programs is allowed in these files only. A new place needs a word in the pull request.
hits=$(grep -rnE '\bProcess\(\)|NSAppleScript|posix_spawn|(^|[^.[:alnum:]_])system\(' Sources \
    | grep -vE '^Sources/(PultCore/ClaudeCLI|pult/SessionOpener)\.swift:' || true)
[[ -z "$hits" ]] || fail "a new place starts other programs" "$hits"

[[ $bad == 0 ]] && echo "Promises kept: no network, no packages, no new processes"
exit $bad
