#!/usr/bin/env bash
# Settings for the wfx-loot guard. Every hook and the CI workflow read this file.
# Edit the values to fit your project; the defaults are the safest choice.

# 1 = block every tracked .vscode/ file (safest — nothing in .vscode can auto-run).
# 0 = allow shared .vscode/ files, but still block auto-run tasks and known loader files.
GUARD_BLOCK_VSCODE_FOLDER=1

# 1 = block Gradle files that run outside commands (exec, commandLine, ProcessBuilder, …)
#     or hook into preBuild. A normal Flutter build never needs these.
# 0 = switch the Gradle check off (only if your build truly needs such commands).
GUARD_STRICT_GRADLE=1

# Optional: paths that may exist only on development branches (for example AI-assistant
# config), and the branches they must never reach. Leave GUARD_DEV_ONLY_PATHS empty to
# switch this check off.
GUARD_DEV_ONLY_PATHS=""
# GUARD_DEV_ONLY_PATHS="CLAUDE.md GEMINI.md SKILLS.md .claude .gemini"
GUARD_PROTECTED_BRANCHES="main staging production"
