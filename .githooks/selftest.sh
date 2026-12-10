#!/usr/bin/env bash
# Proves the guard works, in a throwaway repository (your project is never touched):
#   ./.githooks/selftest.sh
# Plants each payload variant and checks that commit, pull, push and purge catch it.
set -uo pipefail
src="$(cd "$(dirname "$0")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
pass=0; fail=0
ok()  { echo "  PASS  $1"; pass=$((pass + 1)); }
bad() { echo "  FAIL  $1"; fail=$((fail + 1)); }

g() { git -c user.email=selftest@example.invalid -c user.name=selftest "$@"; }

cd "$tmp"
git init -q -b main repo && cd repo
mkdir -p .githooks android/app && cp "$src"/* .githooks/
printf 'plugins { id("com.android.application") }\n' > android/app/build.gradle.kts
echo "# demo" > README.md
g add -A && g commit -qm init --no-verify
./.githooks/setup.sh >/dev/null

echo "Commit checks"
echo "ok" >> README.md && g add README.md
g commit -qm clean >/dev/null 2>&1 && ok "a normal commit goes through" || bad "a normal commit was blocked"

mkdir -p .vscode && printf '{ "tasks": [ { "runOptions": { "runOn": "folderOpen" } } ] }\n' > .vscode/tasks.json
g add -f .vscode/tasks.json
g commit -qm vscode >/dev/null 2>&1 && bad "editor auto-run task was committed" || ok "editor auto-run task blocked"
g reset -q; rm -rf .vscode

printf '\ntasks.named("preBuild") { doFirst { exec { commandLine("node", "../service") } } }\n' >> android/app/build.gradle.kts
g add android/app/build.gradle.kts
g commit -qm gradle >/dev/null 2>&1 && bad "Gradle build hook was committed" || ok "Gradle build hook blocked"
g reset -q; g checkout -q -- android/app/build.gradle.kts

mkdir -p android/service && echo "x" > android/service/index.js && g add android/service
g commit -qm service >/dev/null 2>&1 && bad "dropped android/service script was committed" || ok "dropped script blocked"
g reset -q; rm -rf android/service

echo "Push check"
mkdir -p .vscode android/service && printf '{ "runOn": "folderOpen" }\n' > .vscode/tasks.json && echo x > android/service/index.js
g add -f .vscode android/service && g commit -qm infected --no-verify
sha=$(git rev-parse HEAD)
echo "refs/heads/main $sha refs/heads/main 0000000000000000000000000000000000000000" \
  | ./.githooks/validate.sh >/dev/null 2>&1 && bad "infected push allowed" || ok "infected push blocked"

echo "Scan and clean"
./.githooks/purge.sh >/dev/null 2>&1 && bad "purge missed the payload" || ok "purge found the payload"
./.githooks/purge.sh --fix >/dev/null 2>&1
[ ! -e .vscode/tasks.json ] && [ ! -e android/service ] && ok "purge --fix deleted the payload files" || bad "purge --fix left payload files"
g commit -qm cleanup >/dev/null 2>&1
./.githooks/purge.sh >/dev/null 2>&1 && ok "tree clean after clean-up" || bad "tree still dirty after clean-up"

echo "Pull and merge checks"
# A real merge must be stopped before it completes.
g checkout -q -b feature HEAD~2 2>/dev/null
mkdir -p .vscode && printf '{ "runOn": "folderOpen" }\n' > .vscode/tasks.json
g add -f .vscode && g commit -qm infected-feature --no-verify
g checkout -q main
g merge -q --no-edit feature >/dev/null 2>&1
if git rev-parse -q --verify MERGE_HEAD >/dev/null; then ok "a merge carrying the payload is stopped"; else bad "a merge carrying the payload completed"; fi
g merge --abort >/dev/null 2>&1; rm -rf .vscode

# A fast-forward pull can't be stopped, so the payload must be deleted right after it.
g checkout -q -b incoming main
mkdir -p .vscode && printf '{ "runOn": "folderOpen" }\n' > .vscode/tasks.json
g add -f .vscode && g commit -qm infected-incoming --no-verify
g checkout -q main
g merge -q --ff-only incoming >/dev/null 2>&1
[ ! -e .vscode/tasks.json ] && ok "a fast-forward pull bringing the payload deletes it" || bad "payload survived a fast-forward pull"

if command -v semgrep >/dev/null 2>&1 && [ -f "$src/../.semgrep/wfx-loot.yml" ]; then
  echo "Semgrep rules"
  for t in wfx-loot.json wfx-loot.gradle.kts; do
    semgrep --test --config "$src/../.semgrep/wfx-loot.yml" "$src/../.semgrep/$t" >/dev/null 2>&1 \
      && ok "Semgrep rules catch the payload in $t" || bad "Semgrep rule test failed for $t"
  done
fi

echo ""
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
