#!/usr/bin/env bash
# Checks what is about to be pushed (refs on stdin, as git gives them to pre-push):
#  - the pushed branch must not contain a wfx-loot payload;
#  - the new commits must not add one;
#  - optional: protected branches must not carry dev-only paths (see config.sh).
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
# shellcheck source=lib.sh
source .githooks/lib.sh

zero_sha="0000000000000000000000000000000000000000"
blocked=0

while read -r local_ref local_sha _remote_ref remote_sha; do
  [ "$local_sha" = "$zero_sha" ] && continue # deleting a branch

  branch=${local_ref#refs/heads/}

  tip_report=$(guard_scan_tree "$local_sha")
  if [ -n "$tip_report" ]; then
    echo "pre-push: blocked — $branch contains a known wfx-loot payload:" >&2
    printf '%s\n' "$tip_report" | sed 's/^/    /' >&2
    blocked=1
  fi

  if guard_is_protected_branch "$branch"; then
    found=$(guard_dev_only_paths_at "$local_sha")
    if [ -n "$found" ]; then
      echo "pre-push: blocked — $branch would carry development-only paths:" >&2
      printf '%s\n' "$found" | sed 's/^/    /' >&2
      blocked=1
    fi
  fi

  if [ "$remote_sha" = "$zero_sha" ]; then
    commits=$(git rev-list "$local_sha" --not --remotes 2>/dev/null || true)
  else
    commits=$(git rev-list "$remote_sha..$local_sha" 2>/dev/null || true)
  fi
  [ -z "$commits" ] && continue

  # shellcheck disable=SC2086
  if ! report=$(guard_check_commits --no-walk $commits); then
    echo "pre-push: blocked — commits being pushed add a known wfx-loot payload:" >&2
    printf '%s\n' "$report" | sed 's/^/    /' >&2
    blocked=1
  fi
done

if [ "$blocked" -ne 0 ]; then
  echo "" >&2
  echo "Push rejected. Fix or drop the offending commit(s) — don't bypass this check." >&2
  exit 1
fi
exit 0
