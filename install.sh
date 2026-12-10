#!/usr/bin/env bash
# Installs the wfx-loot guard into a project:
#   ./install.sh /path/to/your/project          (refuses to overwrite existing files)
#   ./install.sh /path/to/your/project --force  (overwrites, keeping .bak copies)
# Copies .githooks/, the Semgrep rules and the CI workflow, ignores .vscode/, activates the
# hooks, and scans.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
target="${1:-}"
force=0
[ "${2:-}" = "--force" ] && force=1

if [ -z "$target" ] || [ ! -d "$target" ]; then
  echo "Usage: ./install.sh /path/to/your/project [--force]" >&2
  exit 1
fi
target="$(cd "$target" && pwd)"
if ! git -C "$target" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "$target is not a git repository. Run 'git init' there first." >&2
  exit 1
fi

files=(.githooks/config.sh .githooks/lib.sh .githooks/setup.sh .githooks/pre-commit
  .githooks/pre-merge-commit .githooks/post-merge .githooks/pre-push .githooks/validate.sh
  .githooks/purge.sh .githooks/selftest.sh .github/workflows/wfx-loot-guard.yml
  .semgrep/wfx-loot.yml .semgrep/wfx-loot.json .semgrep/wfx-loot.gradle.kts)

conflicts=()
for f in "${files[@]}"; do
  if [ -e "$target/$f" ] && ! cmp -s "$here/$f" "$target/$f"; then conflicts+=("$f"); fi
done
if [ "${#conflicts[@]}" -gt 0 ] && [ "$force" -ne 1 ]; then
  echo "These files already exist in $target and differ:" >&2
  printf '    %s\n' "${conflicts[@]}" >&2
  echo "Merge them by hand, or re-run with --force (old versions are kept as .bak)." >&2
  exit 1
fi

for f in "${files[@]}"; do
  mkdir -p "$target/$(dirname "$f")"
  [ -e "$target/$f" ] && [ "$force" -eq 1 ] && cp "$target/$f" "$target/$f.bak"
  cp "$here/$f" "$target/$f"
done

if ! grep -qxE '\.vscode/?' "$target/.gitignore" 2>/dev/null; then
  printf '\n# Editor tasks can auto-run code on folder open — keep editor config out of git.\n.vscode/\n' >> "$target/.gitignore"
  echo "Added .vscode/ to .gitignore."
fi

for line in .semgrep/wfx-loot.json .semgrep/wfx-loot.gradle.kts; do
  grep -qxF "$line" "$target/.semgrepignore" 2>/dev/null || {
    [ -f "$target/.semgrepignore" ] || printf '# Test fixtures for .semgrep/wfx-loot.yml contain the payload on purpose.\n' > "$target/.semgrepignore"
    echo "$line" >> "$target/.semgrepignore"
  }
done

(cd "$target" && ./.githooks/setup.sh)
echo ""
(cd "$target" && ./.githooks/purge.sh) || true
echo ""
echo "Done. Next: commit .githooks/, .semgrep/wfx-loot.*, .semgrepignore, .gitignore and"
echo ".github/workflows/wfx-loot-guard.yml, then make 'wfx-loot guard' a required status check."
