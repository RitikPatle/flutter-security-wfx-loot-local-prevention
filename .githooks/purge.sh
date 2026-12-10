#!/usr/bin/env bash
# On-demand scan and clean-up for every known wfx-loot payload variant (see lib.sh).
# Not a git hook — run it after cloning, after pulling from anywhere you don't fully trust,
# after installing the guard in an existing project, or any time you want to be sure.
#
# Usage:
#   ./.githooks/purge.sh                scan this working tree
#   ./.githooks/purge.sh --fix          scan, then delete payload files found here
#   ./.githooks/purge.sh --all          also fetch and scan the tip of every
#                                       local and remote branch in one go
#   ./.githooks/purge.sh <rev-range>    also list commits in a range that ADDED
#                                       the payload, e.g. origin/main..HEAD
#
# Options combine: ./.githooks/purge.sh --all --fix
# Exit status: 0 = everything scanned is clean, 1 = something was found.
# History is never rewritten and nothing is committed or pushed.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
# shellcheck source=lib.sh
source .githooks/lib.sh

fix=0
all=0
range=""
for arg in "$@"; do
  case "$arg" in
    --fix) fix=1 ;;
    --all) all=1 ;;
    -h|--help) sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) range="$arg" ;;
  esac
done

dirty=0
manual=""

echo "Scanning working tree..."
report=$(guard_scan_tree)
if [ -z "$report" ]; then
  echo "  clean"
else
  dirty=1
  printf '%s\n' "$report" | sed 's/^/  FOUND /'
  if [ "$fix" -eq 1 ]; then
    guard_remove_payload_files "$report"
    echo "  Payload files deleted. Review 'git status' and commit the removal."
  else
    echo "  Re-run with --fix to delete the payload files."
  fi
  edited=$(printf '%s\n' "$report" | grep ': ' || true)
  [ -n "$edited" ] && manual="$manual$edited"$'\n'
fi

if [ "$all" -eq 1 ]; then
  echo ""
  echo "Fetching every remote..."
  git fetch --all --prune --quiet || echo "  warning: fetch failed — scanning the refs already on this machine" >&2
  echo "Scanning the tip of every branch..."
  bad_branches=""
  while IFS= read -r ref; do
    [ -z "$ref" ] && continue
    branch_report=$(guard_scan_tree "$ref")
    if [ -n "$branch_report" ]; then
      dirty=1
      bad_branches="$bad_branches$ref"$'\n'
      echo "  $ref:"
      printf '%s\n' "$branch_report" | sed 's/^/    FOUND /'
    fi
  done < <(git for-each-ref --format='%(refname:short)' refs/heads refs/remotes | grep -v '/HEAD$' | grep -v '^origin$')
  if [ -z "$bad_branches" ]; then
    echo "  every branch is clean"
  else
    echo ""
    echo "  To clean a branch: git switch <branch> && ./.githooks/purge.sh --fix,"
    echo "  then commit and push the removal (ask before pushing a shared branch)."
  fi
fi

if [ -n "$range" ]; then
  echo ""
  echo "Commits in $range that added a payload:"
  if range_report=$(guard_check_commits "$range"); then
    echo "  none"
  else
    dirty=1
    printf '%s\n' "$range_report" | sed 's/^/  /'
    echo "  (Informational — history isn't rewritten. What matters is that branch tips are clean.)"
  fi
fi

if [ -n "$manual" ]; then
  echo ""
  echo "Fix these by hand (they are real files with a trigger added, so they were not deleted):"
  printf '%s' "$manual" | while IFS= read -r line; do
    [ -z "$line" ] && continue
    path=${line%%: *}
    echo "  $line"
    [ -f "$path" ] && grep -nE "$GUARD_TRIGGER_RE|$GUARD_GRADLE_RE" "$path" | sed 's/^/      line /' || true
  done
fi

if [ "$dirty" -ne 0 ]; then
  echo ""
  echo "If you didn't put these there, treat credentials used on the machine that pushed them"
  echo "(GitHub token, SSH keys) as exposed and rotate them."
fi
exit "$dirty"
