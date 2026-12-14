#!/usr/bin/env bash
# Prints the build number of HEAD: the length of the test branch's first-parent history up to the
# newest test commit HEAD contains. Every PR merged into test adds one; promotions to beta/main keep
# the number of the test build they came from. Set TEST_BRANCH to rename the branch, BUILD_OFFSET to
# start above numbers a store has already seen. Needs full history (fetch-depth: 0).
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
B="${TEST_BRANCH:-test}"
OFFSET="${BUILD_OFFSET:-0}"
REF=""
for r in "origin/$B" "$B"; do git rev-parse -q --verify "$r^{commit}" >/dev/null && { REF="$r"; break; }; done
if [[ -z "$REF" ]]; then echo $(( $(git rev-list --count --first-parent HEAD 2>/dev/null || echo 0) + OFFSET )); exit 0; fi
for c in $(git rev-list --first-parent "$REF"); do
  if git merge-base --is-ancestor "$c" HEAD; then echo $(( $(git rev-list --count --first-parent "$c") + OFFSET )); exit 0; fi
done
echo "$OFFSET"
