#!/usr/bin/env bash
# Prints the tag the next release on a channel gets, or nothing when nothing changed.
#   next-version.sh beta    -> vX.Y.(Z+1)   e.g. v0.4.1, v0.4.2
#   next-version.sh stable  -> vX.(Y+1).0   e.g. v0.5.0
# Versions are CORE.STABLE.MINOR: stable always ends in .0, beta never does.
# VERSION (a file in the repo root) is a floor; an unreleased VERSION (1.0.0) names the next stable.
# Tags with a hyphen (v0.4.0-beta.1) are ignored. Needs full history and tags (fetch-depth: 0).
set -euo pipefail
CHANNEL="${1:?usage: next-version.sh beta|stable}"
cd "$(git rev-parse --show-toplevel)"

IFS=. read -r FX FY _ <<<"$(tr -d '[:space:]' < VERSION)"
FLOOR="$FX.$FY.0"
tags() { git tag -l 'v*' | sed -n 's/^v\([0-9]*\.[0-9]*\.[0-9]*\)$/\1/p' | sort -V; }
LATEST="$(tags | tail -1)"
LATEST_STABLE="$(tags | grep '\.0$' | tail -1 || true)"
BASE="$(printf '%s\n%s\n' "${LATEST:-0.0.0}" "$FLOOR" | sort -V | tail -1)"
IFS=. read -r X Y Z <<<"$BASE"

unchanged() { [[ -n "$1" ]] && git diff --quiet "v$1" HEAD; }

case "$CHANNEL" in
  beta)
    if unchanged "$LATEST"; then echo "Nothing changed since v$LATEST." >&2; exit 0; fi
    # Betas follow the newest tag, never an unreleased VERSION: 0.5.3, 0.5.4 -> stable 1.0.0 -> 1.0.1
    IFS=. read -r BX BY BZ <<<"${LATEST:-0.0.0}"
    echo "v$BX.$BY.$((BZ + 1))"
    ;;
  stable)
    if unchanged "$LATEST_STABLE"; then echo "Nothing changed since v$LATEST_STABLE." >&2; exit 0; fi
    if [[ "$BASE" == "$FLOOR" ]] && ! git rev-parse -q --verify "refs/tags/v$FLOOR" >/dev/null; then
      echo "v$FLOOR"
    else
      echo "v$X.$((Y + 1)).0"
    fi
    ;;
  *) echo "usage: next-version.sh beta|stable" >&2; exit 2 ;;
esac
