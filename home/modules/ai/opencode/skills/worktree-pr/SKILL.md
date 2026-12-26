---
name: worktree-pr
description: Do the task in an isolated git worktree on a fresh branch, never in the user's checkout, then push the branch and open a pull request (GitHub) or merge request (GitLab). Use when the user asks for a PR/MR, says "work in a branch/worktree", "don't touch my working tree", or runs /pr; or when project instructions require changes to go through review.
license: MIT
compatibility: opencode
metadata:
  audience: developers
---

# Worktree → branch → PR/MR

The user's main checkout is **theirs**. It may hold uncommitted work in progress.
All of your edits, builds and commits happen in a separate git worktree on a new
branch, and the result is delivered as a PR/MR for review. Nothing lands on the
base branch directly.

## 1. Preflight (read-only)

Run these in the user's checkout without modifying it:

```sh
git rev-parse --show-toplevel                           # repo root; stop if not a git repo
git status --porcelain                                  # note it, do NOT stash/commit/clean it
git remote -v                                           # which remote, which host
git symbolic-ref --short refs/remotes/origin/HEAD       # base branch, e.g. origin/main
```

- **Base branch**: what the user named, else the remote's default branch, else the
  current branch. Run `git fetch origin <base>` so you branch from the latest remote state.
- **Host**: `github.com` (or GitHub Enterprise) → `gh`; GitLab (`gitlab.*` or
  self-hosted) → `glab`, or push options if `glab` is missing. Check auth early
  (`gh auth status` / `glab auth status`) so it doesn't fail at the end.
- **Dirty main checkout**: those changes are *not* in the worktree. If the task
  depends on them, ask the user whether to commit them first or base on them. Never
  move, stash or copy them yourself.
- **Already in a task worktree** (current branch isn't the base, and a PR for it exists
  from earlier in this session): keep working there and push to the same PR. Don't
  open a second one.

## 2. Create the worktree

Branch name: `<type>/<short-kebab-slug>`, where `<type>` is a conventional-commit type
(`feat`, `fix`, `refactor`, `docs`, `chore`, …), e.g. `fix/navidrome-port`. If it
already exists locally or on the remote, add a suffix (`-2`). Never reuse someone
else's branch.

Prefer the harness's own worktree tool if one exists (in OpenCode Code Mode:
`opencode.worktree_create`, then optionally `opencode.session.move` so relative paths
and the shell default to it). Otherwise:

```sh
repo=$(git rev-parse --show-toplevel)
wt="$(dirname "$repo")/$(basename "$repo").worktrees/<slug>"
git worktree add -b <branch> "$wt" origin/<base>
```

Then confirm: `git -C "$wt" rev-parse --abbrev-ref HEAD` prints `<branch>`.

## 3. Work only inside the worktree

- Every file read/edit/write uses a path under `$wt`. Every shell command sets
  `workdir` to `$wt` (or uses `git -C "$wt"`). Double-check paths you copy from
  earlier output: they often point at the main checkout.
- If you notice you edited the main checkout by mistake, stop, tell the user, and
  move the change to the worktree. Don't silently revert anything in the main checkout.
- Untracked/ignored files (`.env`, local secrets, build caches, `node_modules`) don't
  exist in a fresh worktree. Install deps there. Don't copy secrets in. If a secret
  is needed, ask.
- Nix flakes only see tracked files: `git add` new files in the worktree before
  `nix build` / `nix flake check`.

## 4. Verify

Run the project's relevant checks in the worktree (tests, build, linters, type
checks, `nix flake check` …). Fix failures. If something can't be fixed or can't be
run, the PR is opened as a **draft** and the body says exactly what failed or was
skipped, with the output.

## 5. Commit

- Small, logical commits with conventional messages (`type(scope): summary`).
- Review `git -C "$wt" diff --staged` before each commit. No stray files, no
  debug leftovers, no secrets (plaintext keys, tokens, decrypted sops values).
- Never commit to the base branch, never amend/rebase commits you didn't create in
  this task.

## 6. Push and open the PR/MR

Pushing the task branch and opening the PR/MR is the expected outcome of this
skill. Anything beyond that (merging, pushing elsewhere) is not.

```sh
git -C "$wt" push -u origin <branch>
```

Write the description to a temp file (scratchpad), not inline. It contains:
**Summary** (what and why), **Changes** (bullets), **Verification** (commands run
and results, anything skipped), and **Notes** (follow-ups, risks, anything the
reviewer must do, e.g. rebuild / migrate).

GitHub:
```sh
gh pr create --repo <owner/repo> --base <base> --head <branch> \
  --title "<type(scope): summary>" --body-file <file> [--draft]
```

GitLab:
```sh
glab mr create --source-branch <branch> --target-branch <base> \
  --title "<title>" --description "$(cat <file>)" --remove-source-branch --yes [--draft]
# without glab:
git -C "$wt" push -u origin <branch> \
  -o merge_request.create -o merge_request.target=<base> \
  -o merge_request.title="<title>" -o merge_request.remove_source_branch
```

Other host, no CLI, or auth fails: push the branch if possible, then give the user
the compare URL plus the title and body to paste. If there is no remote, stop after
committing and report the branch.

## 7. Report

Tell the user: PR/MR URL (or why there isn't one), branch, worktree path,
verification results, and anything left for them. Leave the worktree in place.
Offer the cleanup command once they're done (after merge):

```sh
git worktree remove "<wt>" && git branch -d <branch>
```

## Guardrails

- Never modify, stash, reset, or clean the user's main checkout.
- Never commit or push to the base branch; never `push --force` anything but your
  own task branch (use `--force-with-lease` even then).
- Never merge, approve, or close the PR/MR, and never enable auto-merge unless the
  user explicitly asks.
- Never remove a worktree or delete a branch that has unpushed or uncommitted work.
- One task → one branch → one PR/MR. Follow-up changes in the same session go to the
  same branch.
