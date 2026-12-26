---
name: korsai
description: MANDATORY in every Rust project (any repo with a Cargo.toml). Run korsai, the compiler-backed whole-workspace Rust linter, and fix the AI slop and cross-crate bugs it reports - blocking-in-async, locks held across await, unwired/dead code, fake implementations, silent errors, unwrap-on-lookup, panics reachable from pub, duplicate bodies, shim re-exports, module cycles. Use after every change to Rust code and before saying the work is done, when the user asks to deslop/lint Rust, or when korsai output shows up.
license: MIT
compatibility: opencode
metadata:
  audience: developers
  category: lint
  upstream: https://github.com/PfauLabs/korsai
---

# korsai - deslop Rust

korsai hooks into `rustc_driver` across every crate and `--test` target in the Cargo
workspace and deterministically reports structural bugs and AI-generated bloat that
`cargo check` and `clippy` miss. Every finding is a repair contract: what is wrong
(`evidence`), what to change (`fix`), and when the code is fine as it is (`legit_if`).

**Rule: in any repo with a `Cargo.toml`, after changing Rust code, run korsai and work
through its findings before reporting the task as done.**

korsai is installed system-wide via the dotfiles flake (`korsai --version`). It builds into
its own `target/korsai` with a bundled sysroot, so it never touches the project's
toolchain, `target/` or rust-analyzer. If `korsai` is missing, tell the user - do not
install it with curl/brew.

## 1. Run it

From the Cargo workspace root (Bazel/Buck2 workspaces: see upstream `docs/bazel.md`, `docs/buck2.md`):

```bash
korsai check . --format json
```

- Pass the project's usual `--features`, `--all-features` or `--target` when code behind
  them matters. `--exclude <pkgs>` only for packages that are not the project's own code
  (e.g. `fuzz`; `xtask` is skipped by default).
- The first run takes about as long as a build.

Exit codes:

- `0` - no failing findings
- `1` - findings to work through
- `2` - korsai could not run (usually a package does not compile). Read stderr, **fix the
  build first, then rerun**. Never treat `2` as clean: whole-workspace rules did not run
  even if the JSON contains some findings.

The JSON is `{ count, suppressed, baselined, findings, notes }`. Each finding has `rule`,
`severity`, `message`, `location` (`file`, `line`, `column`, `end_line`, `end_column`),
`evidence`, `fix`, `legit_if`, `suppress` and `docs_url`.

For a quick human-readable view: `korsai check` (all rules) or `korsai check --profile slop`
(high-precision slop only) - but use the full JSON run for the actual loop.

## 2. Mechanical fixes (`korsai fix`)

```bash
korsai fix --dry-run .   # preview
korsai fix .
```

Handles `pub-without-workspace-user` (`pub` -> `pub(crate)`), `accessor-beside-pub-field`,
`unwired-code` (deletes unreferenced code), `shim-reexport`, `synonym-function`. It verifies
each batch with `cargo check` and reverts what breaks.

- It edits many files: run it only when the user asked for findings to be fixed / the repo
  to be deslopped, not as a side effect of a small task.
- It refuses a dirty tree. Ask the user to commit or stash, or ask before `--allow-dirty`.
- Afterwards review `git diff` and run the tests - a build is not proof behavior is unchanged.

## 3. Work through every finding

Open the code at `location`, read `evidence`, and for a rule new to you read `docs_url`.
Verify each evidence line yourself - the linter can be wrong. Each finding ends one of three ways:

**Right, and the code should change** (`legit_if` does not describe this code). Apply the
`fix`, update affected callers and tests, build, run tests. A fix keeps behavior: if a test
fails you misread the finding - undo and look again. If the fix reaches past the task
(public API, another module's design, many files), describe it and ask first.

**Right, but the code needs this shape** (`legit_if` holds). Keep the code; put the
`suppress` comment above the reported line with a reason naming *what makes it legitimate*:

```rust
// korsai-ignore[silent-error]: best-effort socket close on shutdown
let _ = stream.shutdown();
```

If you cannot tell whether `legit_if` holds, ask the user.

**Wrong** (an evidence line is false, or the fix would break correct code). Only call it
wrong when you can point at the false evidence line or the test the fix breaks. Suppress
with a reason saying what korsai missed, tell the user, and offer to report it (section 6).

Then **rerun korsai**: one fix often exposes the next (removing a wrapper leaves the next
one hollow). Repeat until exit `0` or every remaining finding has been raised with the user.

### Never game the linter

Close a finding only with a real fix, a truthful suppression, or a question to the user. Never:

- rename, wrap, or split code just so the check stops matching;
- fake uses: dummy reads, `let _ = x`, a test that only calls code so it counts as used;
- pass a dummy argument just so a parameter looks needed;
- add `pub` to non-API code, or move code under skipped paths / mark it `@generated`;
- replace a check only a bug can fail (index, `unwrap`) with a `get` that skips or defaults -
  the bug goes silent instead of away;
- use `--only`, `--ignore`, `--profile`, `--baseline`, or edit `[workspace.metadata.korsai]`,
  `[package.metadata.korsai]` or `korsai.toml` without the user asking;
- write vague suppression reasons ("needed", "intentional", restating the rule).

If the honest fix is too big for now, say so and leave the finding open.

## 4. Rust-specific guidance

### Panics: let the compiler hold the bound

`panic-reachable-from-pub` and `unwrap-on-lookup` often guard a fact the code already
knows. State that fact in the code's shape so the compiler checks it, and both the panic and
the finding disappear:

| The code knows | Write it as |
|---|---|
| two lists have one length (`a[i]`, `b[i]`) | `a.iter().zip(&b)` |
| a position found earlier still points at the item | carry `&T` / `&mut T`; finders return the item, not its index |
| the slice is non-empty (`v[0]`, `&v[1..]`) | `split_first`, `first`, `let [first, rest @ ..] = v` |
| counts add up to the length (`&v[at..at + n]`) | `split_at_checked(n)` off the front; fail once if they don't add up |
| neighbours with one key form a group | `chunk_by` |
| removing the item that matched (`v.remove(i)`) | `extract_if` |
| `names[i]` and `prices[i]` describe one thing | one `Vec` of a struct |
| an index into an append-only list the code owns | an index newtype only the `push` constructs |
| an `Option` is always `Some` in one state | an enum variant for that state holding the value |

Return `Option`/`Result` only where outside input can fail the check.

Poisoned `Mutex`/`RwLock` findings: follow the `lock analysis` line in `evidence` - remove
panics from code under the guard, pack <= 64-bit state into an atomic, or move state into an
owning task behind a channel. Never `if let Ok(g) = m.lock()` without an `else`; don't swap
to `parking_lot` or `PoisonError::into_inner` without asking.

Suppress panics only where the reason cannot live in a type: another crate's contract, a
constant parsed at runtime, or the single accessor where an index newtype meets its `Vec`.

### Suppression placement

`// korsai-ignore[<rule>]: <reason>` covers the next code line (past blank lines, comments
and attributes) or its own line when trailing code. `// korsai-ignore-file[<rule>]: <reason>`
covers the file. Declaration-level (once, not at every use):

- `field-leak` - on the field
- `module-cycle` - on the `mod` item of any one module in the cycle
- `panic-reachable-from-pub` / `unwrap-on-lookup` - on the `impl Index` block

Rewrite legacy `// korsai: allow(<rule>) — <reason>` comments into the new form when touched.

### Config (suggest, never edit without asking)

When the same suppression keeps repeating, suggest instead: crate models
(`[workspace.metadata.korsai.models]`), rule options such as
`[workspace.metadata.korsai.rules.panic-reachable-from-pub] allow = [...]`, or per-package
`[package.metadata.korsai] ignore = ["<rule>"]` - narrowest scope first.

## 5. Notes and baselines

- Notes don't affect the exit code but act on them: delete unused suppressions; fix
  suppressions with no reason or unknown rule names (they are ignored, so the finding is back).
- Baselines (`--write-baseline` / `--baseline korsai-baseline.json`) only when the user asks.
  Never add new findings to a baseline to get a clean run.

## 6. False positives

Ask the user once, listing all false positives from the run, whether to report them.
Issues are public - file nothing without a yes. If yes:

1. In a scratch dir, build a minimal Cargo project that still triggers the finding, with all
   names/strings/paths replaced by neutral ones - no line of the user's code goes in unchanged.
   Confirm korsai still reports the same rule for the same reason.
2. Title `<rule>: <what korsai gets wrong>`; body sections: `### Rule`, `### korsai version`,
   `### Rust toolchain` (if pinned), `### Reproduction`, `### Finding` (text format output),
   `### Why it is wrong`.
3. Show the user the text, and after approval run
   `gh issue create --repo PfauLabs/korsai --title ... --body-file ...` (or give them the text
   and `https://github.com/PfauLabs/korsai/issues/new?template=false-positive.yml`).
4. Put the issue URL into the suppression reason.

## 7. Report

Tell the user: what you fixed, what you suppressed and why, false positives found (and
whether reported), and remaining open findings with your question about each.
