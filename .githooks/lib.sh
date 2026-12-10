#!/usr/bin/env bash
# Shared wfx-loot detection, sourced by every hook, purge.sh and the CI workflow — one
# place, so every check catches every variant. Not a hook itself.
#
# Variants detected:
#  1. Editor auto-run: a tracked .vscode/tasks.json task that runs on folder open (with
#     automatic tasks allowed), launching an obfuscated loader such as .vscode/inj.
#  2. Build hook: a dropped script (e.g. android/service) run from Gradle's preBuild, so it
#     runs on every build — on developer machines and on CI.

# shellcheck source=config.sh
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"

if [ "${GUARD_BLOCK_VSCODE_FOLDER:-1}" = "1" ]; then
  _guard_vscode_re='(^|/)\.vscode(/|$)'
else
  _guard_vscode_re='(^|/)\.vscode/(inj|ini)$'
fi

# Paths that are the payload itself: safe to delete outright.
GUARD_BAD_PATH_RE="${_guard_vscode_re}|(^|/)inj\$|^android/service(/|\$)"

# Auto-run trigger strings, in any file.
GUARD_TRIGGER_RE='"runOn"[[:space:]]*:[[:space:]]*"folderOpen"|"?task\.allowAutomaticTasks"?[[:space:]]*:[[:space:]]*(true|"on")'

# Only checked in *.gradle / *.gradle.kts, and only when GUARD_STRICT_GRADLE=1.
GUARD_GRADLE_RE='commandLine|ProcessBuilder|Runtime\.getRuntime|providers\.exec|(^|[^[:alnum:]_.])exec[[:space:]]*[({]|android/service|\.\./service|preBuild.*(dependsOn|doFirst|doLast|finalizedBy)'

# The guard's own files (and its Semgrep rule and test fixtures) name these patterns on
# purpose, so they are never scanned for them.
GUARD_SELF_PATHSPEC=(':!.githooks' ':!.github/workflows/wfx-loot-guard.yml'
  ':!.semgrep/wfx-loot.yml' ':!.semgrep/wfx-loot.json' ':!.semgrep/wfx-loot.gradle.kts')

# stdin: paths, one per line. Prints the ones that are payload files.
guard_bad_paths() {
  grep -E "$GUARD_BAD_PATH_RE" || true
}

# stdin: a unified diff. Prints "path: line" for every ADDED line matching a trigger.
guard_bad_added_lines() {
  G_T="$GUARD_TRIGGER_RE" G_G="$GUARD_GRADLE_RE" G_S="${GUARD_STRICT_GRADLE:-1}" awk '
    BEGIN { trig = ENVIRON["G_T"]; gradle = ENVIRON["G_G"]; strict = ENVIRON["G_S"] }
    /^\+\+\+ / { file = substr($0, 7); next }
    /^\+/ {
      line = substr($0, 2)
      if (line ~ trig || (strict == "1" && file ~ /\.gradle(\.kts)?$/ && line ~ gradle)) print file ": " line
    }'
}

# Scans one tree: a commit/branch given as $1, or the working tree's tracked files when
# called with no argument. Prints one finding per line, empty when clean:
#   "path"            a payload file (safe to delete)
#   "path: <reason>"  a real file with a trigger added (fix by hand)
guard_scan_tree() {
  local rev="${1:-}" files hit
  if [ -n "$rev" ]; then
    files=$(git ls-tree -r --name-only "$rev" 2>/dev/null || true)
  else
    files=$(git ls-files 2>/dev/null || true)
  fi
  printf '%s\n' "$files" | guard_bad_paths

  _guard_grep() { # $1 = regex, rest = pathspec
    local re="$1"; shift
    if [ -n "$rev" ]; then
      git grep -I -l -E "$re" "$rev" -- "$@" 2>/dev/null | while IFS= read -r hit; do printf '%s\n' "${hit#"$rev":}"; done
    else
      git grep -I -l -E "$re" -- "$@" 2>/dev/null
    fi
    return 0
  }
  _guard_grep "$GUARD_TRIGGER_RE" . "${GUARD_SELF_PATHSPEC[@]}" | { grep -vE "$GUARD_BAD_PATH_RE" || true; } \
    | sed 's/$/: editor auto-run trigger/'
  if [ "${GUARD_STRICT_GRADLE:-1}" = "1" ]; then
    _guard_grep "$GUARD_GRADLE_RE" '*.gradle' '*.gradle.kts' "${GUARD_SELF_PATHSPEC[@]}" | { grep -vE "$GUARD_BAD_PATH_RE" || true; } \
      | sed 's/$/: Gradle runs an outside command or hooks preBuild/'
  fi
}

# Args: anything `git rev-list` accepts. Prints what each commit ADDED that matches and
# returns 1 if anything did. Commits that only delete the payload are not reported.
guard_check_commits() {
  local commit paths lines found=0
  for commit in $(git rev-list "$@" 2>/dev/null || true); do
    paths=$(git diff-tree --root -r -m --first-parent --no-commit-id --name-only --diff-filter=ACMR "$commit" 2>/dev/null | guard_bad_paths)
    lines=$(git diff-tree --root -r -m --first-parent --no-commit-id -p "$commit" -- . "${GUARD_SELF_PATHSPEC[@]}" 2>/dev/null | guard_bad_added_lines)
    if [ -n "$paths$lines" ]; then
      echo "commit $commit:"
      printf '%s\n%s\n' "$paths" "$lines" | grep -v '^$' | sed 's/^/    /'
      found=1
    fi
  done
  return "$found"
}

# Staged changes (pre-commit, pre-merge-commit). Reports to stderr, returns non-zero when
# the next commit would carry the payload.
guard_check_index() {
  local paths lines
  paths=$(git diff --cached --name-only --diff-filter=ACMR 2>/dev/null | guard_bad_paths)
  lines=$(git diff --cached -- . "${GUARD_SELF_PATHSPEC[@]}" 2>/dev/null | guard_bad_added_lines)
  [ -z "$paths$lines" ] && return 0
  echo "blocked: staged changes match a known wfx-loot payload pattern:" >&2
  printf '%s\n%s\n' "$paths" "$lines" | grep -v '^$' | sed 's/^/    /' >&2
  return 1
}

# Deletes the payload files listed in a guard_scan_tree report (lines without ": ").
# Real files that only carry a trigger are left alone — deleting them could break the build.
guard_remove_payload_files() {
  local f
  while IFS= read -r f; do
    case "$f" in ''|*': '*) continue ;; esac
    git rm -r -f --quiet -- "$f" 2>/dev/null || rm -rf -- "$f"
  done <<< "$1"
}

# Prints dev-only paths tracked at $1 (a commit). Empty when the check is off or clean.
guard_dev_only_paths_at() {
  [ -z "${GUARD_DEV_ONLY_PATHS:-}" ] && return 0
  # shellcheck disable=SC2086
  git ls-tree -r --name-only "$1" -- $GUARD_DEV_ONLY_PATHS 2>/dev/null || true
}

# Returns 0 when $1 (a branch name) is listed in GUARD_PROTECTED_BRANCHES.
guard_is_protected_branch() {
  local b
  for b in ${GUARD_PROTECTED_BRANCHES:-}; do [ "$b" = "$1" ] && return 0; done
  return 1
}
