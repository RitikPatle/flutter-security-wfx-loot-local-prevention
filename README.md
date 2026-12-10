# flutter-security-wfx-loot-local-prevention

Drop-in protection for any git repository (built for Flutter projects) against **wfx-loot**: a
repository-poisoning attack that hides an auto-running script in your project, so it runs on your
machine the moment you open the folder or build the app.

It is a set of git hooks, Semgrep rules and one GitHub Actions workflow. Only `bash` and `git` are
required; Semgrep and gitleaks are used automatically when installed.
Copy it in with one command, and every commit, pull, merge and push is checked.

---

## 1. What the attack is

"wfx-loot" is the name used here for a family of attacks that have hit real Flutter repositories.

1. **Someone gets push access.** Usually a leaked or stolen git token, a compromised developer
   machine, or a malicious contributor.
2. **They commit a booby-trapped file** that looks like normal project config.
3. **You pull and open the project.** The file runs code on *your* machine automatically.
4. **It loots the machine:** this kind of payload typically tries to steal git tokens, SSH keys,
   cloud and store credentials, browser data and crypto wallets, and to use stolen git access to
   push itself into more repositories.

It comes in two known forms:

### Variant 1 — Editor auto-run task

- A `.vscode/tasks.json` is committed with a task whose `runOn` option is set to `folderOpen`.
- Often a `.vscode/settings.json` turns on `task.allowAutomaticTasks`, which removes VS Code's
  "allow automatic tasks?" prompt.
- The task starts an obfuscated loader hidden next to it (seen as `.vscode/inj` or `.vscode/ini`).
- **Opening the folder in VS Code is enough** — you don't have to run or build anything.

### Variant 2 — Build hook

- A script is dropped somewhere in the project (seen as `android/service`).
- A Gradle file is edited to run it from the `preBuild` step (`exec`, `commandLine`, …).
- **Every build runs it** — on every developer's machine *and* on CI, where secrets live.

### Signs you've been hit

- A `.vscode/` folder appears in a pull you didn't expect, or files named `inj` / `ini`.
- Gradle files gain `exec`, `commandLine`, `ProcessBuilder` or `preBuild` lines nobody wrote.
- Commits from your account that you didn't make, or pushes at odd hours.

---

## 2. Set it up in a project (2 minutes)

```bash
git clone https://github.com/RitikPatle/flutter-security-wfx-loot-local-prevention.git
cd flutter-security-wfx-loot-local-prevention
./install.sh /path/to/your/flutter/project
```

The installer:

1. copies `.githooks/`, `.semgrep/wfx-loot.*` and `.github/workflows/wfx-loot-guard.yml` into
   your project
   (it refuses to overwrite different existing files unless you pass `--force`, which keeps
   `.bak` copies);
2. adds `.vscode/` to your `.gitignore` and the Semgrep test fixtures to `.semgrepignore`;
3. activates the hooks for that clone (`git config core.hooksPath .githooks`);
4. scans the project once.

Then, in your project:

```bash
./.githooks/selftest.sh          # proves every check works (uses a throwaway repo)
./.githooks/purge.sh --all       # scans every branch for an existing infection
git add .githooks .semgrep .semgrepignore .github/workflows/wfx-loot-guard.yml .gitignore
git commit -m "Add wfx-loot guard"
```

Finally, on GitHub: **Settings → Branches → branch protection → require the
"wfx-loot guard" status check** on your important branches. That is what stops a poisoned push
from a machine that doesn't have the hooks.

**Every teammate runs once after cloning:** `./.githooks/setup.sh`

### Manual setup (without the installer)

Copy `.githooks/` and `.github/workflows/wfx-loot-guard.yml` into the project root, add `.vscode/`
to `.gitignore`, and run `./.githooks/setup.sh`.

---

## 3. What protects you, and when

| Check | Runs when | What it does |
|---|---|---|
| `pre-commit` | you commit | blocks a commit that adds a payload; runs gitleaks on staged changes if installed |
| `pre-merge-commit` | a merge creates a commit | stops the merge if the result carries a payload (`git merge --abort` to back out) |
| `post-merge` | **any** pull or merge, including fast-forward | can't block, so it **deletes payload files at once** and warns loudly |
| `pre-push` | you push | blocks if the branch contains a payload or new commits add one; then runs every Semgrep rule in `.semgrep/` (including `wfx-loot.yml`) if Semgrep is installed |
| `purge.sh` | whenever you run it | scans this tree, every branch (`--all`), commit ranges; `--fix` deletes payload files |
| `.semgrep/wfx-loot.yml` | pre-push and CI | a second, independent detector that reads JSON and Gradle files structurally |
| `wfx-loot-guard.yml` | every push and pull request on GitHub | the same checks plus the Semgrep rules (tested first) server-side — can't be skipped with `--no-verify` |

The hooks share **one** detector, `.githooks/lib.sh`; Semgrep adds a second, independent one, so a
mistake in either is caught by the other.

What counts as a payload:

- **Payload files** (deleted automatically): anything tracked under `.vscode/` (by default), files
  named `inj`, and `android/service`.
- **Triggers in real files** (reported for a hand fix, never deleted): a task set to run on folder
  open or automatic tasks switched on in any file, and outside-command calls or `preBuild` hooks in
  `*.gradle` / `*.gradle.kts`.

Commits that only *remove* a payload are never reported, and old payload commits already in shared
history don't fail new branches.

---

### Semgrep rules (`.semgrep/wfx-loot.yml`)

| Rule | Flags |
|---|---|
| `wfx-loot-editor-task-runs-on-folder-open` | an editor task whose `runOn` option is `folderOpen` (JSON files) |
| `wfx-loot-editor-automatic-tasks-allowed` | `task.allowAutomaticTasks` switched on (JSON files) |
| `wfx-loot-gradle-runs-outside-command` | `exec`, `commandLine`, `ProcessBuilder`, `providers.exec`, `Runtime.getRuntime()`, `preBuild` hooks, or a path to a dropped `service` script in `*.gradle` / `*.gradle.kts` |

```bash
brew install semgrep                                              # or: pip install semgrep
semgrep scan --config .semgrep/wfx-loot.yml --error               # scan the project
semgrep --test --config .semgrep/wfx-loot.yml .semgrep/wfx-loot.json        # prove the rules
semgrep --test --config .semgrep/wfx-loot.yml .semgrep/wfx-loot.gradle.kts
```

`.semgrep/wfx-loot.json` and `.semgrep/wfx-loot.gradle.kts` are test fixtures that contain the
payload on purpose; they are listed in `.semgrepignore` and skipped by the hooks.

## 4. Everyday commands

```bash
./.githooks/purge.sh                 # scan this working tree
./.githooks/purge.sh --all           # fetch and scan the tip of every branch
./.githooks/purge.sh --fix           # delete payload files found here
./.githooks/purge.sh origin/main..HEAD   # list commits in a range that added a payload
./.githooks/selftest.sh              # prove the guard works
```

`purge.sh` exits with `1` when it finds something, so you can use it in scripts and CI.

---

## 5. If you find it

1. **Don't open the folder in VS Code** and don't build until it's clean.
2. Run `./.githooks/purge.sh --all` to see which branches are affected.
3. On each affected branch: `git switch <branch> && ./.githooks/purge.sh --fix`, fix any Gradle
   lines it lists by hand, commit, push.
4. **Rotate credentials** on every machine that opened or built the infected project, and on the
   account that pushed it: git tokens / personal access tokens, SSH keys, cloud and store keys,
   CI secrets. Deleting the files does not undo what already ran.
5. Check your git host's audit log for pushes you didn't make and remove unknown tokens and deploy
   keys.
6. Make the workflow a required check so it can't happen silently again.

---

## 6. Configuration — `.githooks/config.sh`

| Setting | Default | Meaning |
|---|---|---|
| `GUARD_BLOCK_VSCODE_FOLDER` | `1` | `1` blocks every tracked `.vscode/` file (safest). `0` allows shared files like `launch.json` but still blocks auto-run tasks and loader files. |
| `GUARD_STRICT_GRADLE` | `1` | Blocks outside commands and `preBuild` hooks in Gradle files. Set `0` only if your build genuinely needs them. |
| `GUARD_DEV_ONLY_PATHS` | empty | Optional: paths allowed only on development branches (e.g. AI-assistant config `CLAUDE.md GEMINI.md SKILLS.md .claude .gemini`). Empty = off. |
| `GUARD_PROTECTED_BRANCHES` | `main staging production` | Branches that must never contain `GUARD_DEV_ONLY_PATHS`. |

### Adding a new variant

Add its file path to `GUARD_BAD_PATH_RE` or its trigger text to `GUARD_TRIGGER_RE` /
`GUARD_GRADLE_RE` in `.githooks/lib.sh`, add a matching Semgrep rule with `ruleid:` / `ok:` cases
in the fixtures, add a case to `selftest.sh`, and run both tests. Every hook and the workflow pick
it up automatically.

---

## 7. Limits — read this

- Local hooks only protect clones that ran `setup.sh`, and `--no-verify` skips them. The
  **required** GitHub check is the real gate.
- It recognises the known patterns. It is not an antivirus — keep tokens short-lived and scoped,
  use 2-step verification, and review unexpected changes to config and build files.
- It never rewrites history. Old payload commits stay in history; what matters is that every
  branch tip is clean.

## 8. Remove it

`git config --unset core.hooksPath`, then delete `.githooks/`, `.semgrep/wfx-loot.*`, the two
fixture lines in `.semgrepignore`, and `.github/workflows/wfx-loot-guard.yml`.

---

## Contents

```
install.sh                           one-command installer
.githooks/
  config.sh                          your settings
  lib.sh                             all detection rules (shared)
  setup.sh                           activates the hooks for a clone
  pre-commit, pre-merge-commit       block before a commit exists
  post-merge                         cleans up after any pull
  pre-push, validate.sh              block before anything leaves your machine
  purge.sh                           on-demand scan / clean-up
  selftest.sh                        proves it all works
.semgrep/
  wfx-loot.yml                       Semgrep rules (second detector)
  wfx-loot.json, wfx-loot.gradle.kts rule test fixtures (contain the payload on purpose)
.semgrepignore                       keeps the fixtures out of normal scans
.github/workflows/wfx-loot-guard.yml the same checks on GitHub
```

---

Author: Ritik Patle · Copyright © 2026 Ritik Patle · Free to use under the [MIT License](LICENSE).
