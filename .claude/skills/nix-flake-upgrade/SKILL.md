---
name: nix-flake-upgrade
description: This skill should be used when the user asks to "upgrade flake", "update flake inputs", "update nix packages", "refresh the lock file", "run a flake update", or mentions upgrading nix-darwin/home-manager dependencies.
---

# Nix Flake Upgrade

## Overview

Orchestrate an end-to-end nix flake input upgrade: stash any working changes, create a dated upgrade branch, run `nix flake update --commit-lock-file`, check and update the OKF and Seihou release pins, build to verify the upgrade, merge back to master, and restore the stash. The entire workflow runs autonomously — only stop on failure.

## Autonomous Operation

**CRITICAL:** Execute the entire workflow without confirmation prompts. Do not ask "Should I proceed?" or "Is this okay?" at any step. Run each step, verify its result, and move to the next. Only stop when a step fails and cannot be automatically resolved.

## Workflow

### Step 0: Prepare Environment

1. Run `mkdir -p "${TMPDIR:-/tmp}"` to ensure the current environment's temporary directory exists (`just` needs it for temporary files).
2. Nix needs write access to `~/.cache/nix/` and access to the Nix store. If the sandbox blocks a `just` or `nix` command, use the current agent's permission mechanism to request the required access. Follow the active environment's approval rules.

### Step 1: Record Starting Branch and Stash Working Changes

1. Record the current branch name (`git branch --show-current`). This is the **starting branch** — it may or may not be `master`.
2. Check for a dirty working tree (`git status`). If there are uncommitted changes:
   - Generate a descriptive stash message: `pre-upgrade-YYYYMMDD: <brief description of changes>`
   - Run `git stash push -u -m "<message>"` — include `-u` to capture meaningful untracked files
   - Record that a stash was created (to restore in Step 6)
3. If the tree is clean, skip stashing and record that no restore is needed.

### Step 2: Switch to Master and Create Upgrade Branch

If not already on `master`, run `git checkout master` before creating the upgrade branch. The upgrade always targets master regardless of which branch was active.

Run `just update-branch` to create or switch to the `update-YYYYMMDD` branch.

**Edge case:** If the branch already exists with prior commits (e.g., a previous failed attempt), `just update-branch` will switch to it. Check the branch state — if it already contains a lock file update commit, consider whether to continue from there or start fresh. If starting fresh, reset to master before proceeding.

### Step 3: Update Flake Inputs

Run `just upgrade` (executes `nix flake update --commit-lock-file`).

This creates an auto-generated commit with the lock file changes. **Do not amend, rewrite, or alter this commit in any way.** Preserve the auto-generated commit message as-is.

### Step 3a: Update OKF and Seihou

Run this step on every upgrade, including when `flake.lock` is already current.
The two CLIs have independent Hackage pins in `overlays/shinzui-tools.nix`.

1. Run `cabal update`, then `cabal list --simple-output '^okf-cli$|^seihou-cli$'`. Compare the latest published release of each CLI with its overlay pin.
2. For each newer release, update its version and source hash. Check the release's Cabal bounds for its core, extensions, and adapters. Resolve dependencies within each tool's package set. When Seihou needs external fixtures, pin the matching release commit and its schema submodule revision. Update the Seihou output name and workaround notes where applicable.
3. Commit any package changes separately from the lock-file commit. After reviewing workarounds, verify both built CLIs before the full system build.

### Step 4: Review Workarounds for Removal

Read `docs/nix-workarounds.md`. It tracks temporary patches added to work around
upstream breakage — each is a candidate for removal once upstream ships a fix,
and an upgrade is exactly when upstream may have fixed it.

For each active workaround:

1. Temporarily revert the workaround (comment out or remove the override/option
   named in the entry).
2. Let Step 5's build test it — if the build still succeeds without the
   workaround, upstream is fixed: delete the workaround entirely (code site
   **and** its entry in `docs/nix-workarounds.md`), staging the changed files.
3. If the build fails without it, restore the workaround and leave the entry.

Reverting several workarounds at once is fine — if the build fails, bisect to
find which are still needed. Keep the auto-generated lock-file commit from Step 3
untouched; commit workaround removals separately with the `commit-message-writer`
skill.

If `docs/nix-workarounds.md` has no active workarounds, skip this step.

### Step 5: Build to Verify

For each of `okf` and `seihou`, build `.#legacyPackages.<system>.<tool>` with
`nix build --no-link --print-out-paths`. Run `bin/<tool> --version` from the
returned store path and check it against the selected release. Then run
`just build` to verify the full configuration.

- On **success**: proceed to Step 6
- On **failure**: enter the Failure Recovery procedure below

**CRITICAL:** Never run `just switch` — only `just build`. Activation is the user's decision.

**Note on build time:** a full rebuild with fresh inputs can exceed 10 minutes
(nixvim, treesitter grammars, etc.). Run `just build` in the background and poll
its log rather than letting a foreground call time out.

### Step 6: Merge, Return to Starting Branch, and Finalize

1. `git checkout master`
2. `git merge --ff-only update-YYYYMMDD`
3. `git branch -d update-YYYYMMDD`
4. If the starting branch (from Step 1) is not `master`, run `git checkout <starting-branch>` to return the user to where they were
5. If a stash was created in Step 1, run `git stash pop`
6. Report results: list updated inputs, report both verified CLI versions and which pins changed, confirm build success, and tell the user to run `just switch` when ready to activate. If returning to a non-master branch, note that master has been upgraded and suggest rebasing if the branch is based on the old master

## Failure Recovery

When `just build` fails:

1. **Diagnose** — Read the build output carefully. Identify the failing derivation, package, or module.
2. **Attempt fixes** — Common fixes include:
   - Updating overlay pins or patches for API changes
   - Adjusting module options for renamed/removed settings
   - Adding missing inputs or overrides
3. **Stage and commit fixes** — Stage specific files by name, then use the `commit-message-writer` skill to create the fix commit. Ensure all referenced files are staged or committed before rebuilding (nix flake rule).
4. **Record the workaround** — If the fix is a *temporary* patch/override for upstream breakage (not a permanent config change), add an entry to `docs/nix-workarounds.md` and leave a `WORKAROUND(YYYY-MM-DD):` comment at the code site pointing back to it. This is what lets a future upgrade know to try removing it.
5. **Rebuild** — Run `just build` again. Repeat fix-rebuild cycles as needed.
6. **If unresolvable** — Report to the user with:
   - The exact error output
   - What was attempted
   - Recommendations for manual resolution

### Abandoning an Upgrade

If the upgrade cannot be completed:

1. `git checkout master`
2. `git branch -D update-YYYYMMDD` (force-delete since it won't merge cleanly)
3. If the starting branch is not `master`, run `git checkout <starting-branch>`
4. If a stash was created, run `git stash pop`
5. Report what happened and why

## Important Rules

- **Never use `git add -A` or `git add .`** — always stage specific files by name
- **Always use the `commit-message-writer` skill** for any fix commits created during failure recovery
- **Never run `just switch`** — only `just build` for verification
- **Never rewrite the lock file auto-commit** — preserve it exactly as generated
- **Stage or commit all files before building** — nix flakes require referenced files to be in git

## Examples

### Successful Run (from master)

```
$ git branch --show-current → master
$ git status → dirty tree with WIP changes
$ git stash push -u -m "pre-upgrade-20260208: wezterm config refactor"
$ just update-branch → created update-20260208
$ just upgrade → flake.lock updated, auto-commit created
$ just build → success
$ git checkout master
$ git merge --ff-only update-20260208
$ git branch -d update-20260208
$ git stash pop → WIP restored

Result: All inputs updated. Run `just switch` to activate.
```

### Successful Run (from feature branch)

```
$ git branch --show-current → feat/new-service
$ git status → dirty tree with WIP changes
$ git stash push -u -m "pre-upgrade-20260208: new service config"
$ git checkout master
$ just update-branch → created update-20260208
$ just upgrade → flake.lock updated, auto-commit created
$ just build → success
$ git checkout master
$ git merge --ff-only update-20260208
$ git branch -d update-20260208
$ git checkout feat/new-service → return to starting branch
$ git stash pop → WIP restored

Result: All inputs updated on master. Run `just switch` to activate.
Consider rebasing feat/new-service onto the updated master.
```

### Failed Build, Then Fixed

```
$ git branch --show-current → master
$ git stash push -u -m "pre-upgrade-20260208: adding new service config"
$ just update-branch → created update-20260208
$ just upgrade → flake.lock updated
$ just build → FAILED: nixvim plugin API changed
  → Read error, identify breaking change in plugin module
  → Edit home/nixvim/plugins.nix to fix the option name
  → git add home/nixvim/plugins.nix
  → Use commit-message-writer skill, commit fix
$ just build → success
$ git checkout master && git merge --ff-only update-20260208
$ git branch -d update-20260208
$ git stash pop

Result: Inputs updated with one fix applied. Run `just switch` to activate.
```
