#!/usr/bin/env bash
# Run once per clone. Git doesn't track .git/hooks, so every clone has to opt in.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
chmod +x .githooks/*.sh .githooks/pre-commit .githooks/pre-merge-commit .githooks/post-merge .githooks/pre-push
git config core.hooksPath .githooks
echo "wfx-loot guard active on this clone (core.hooksPath = .githooks)."
echo "Scan now: ./.githooks/purge.sh --all"
command -v gitleaks >/dev/null 2>&1 || echo "Optional: brew install gitleaks   (secret scan on commit)"
