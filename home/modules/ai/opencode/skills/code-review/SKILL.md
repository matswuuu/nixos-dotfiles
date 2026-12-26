---
name: code-review
description: Review code changes, diffs, PRs/MRs or files for correctness, edge cases, error handling, design and maintainability, and report findings by severity without changing code. Use whenever the user asks to review code, look over a diff/PR/patch, sanity-check changes before committing or merging, or runs /review - even when they only say "look at this", "is this ok?" or paste a diff. For security-focused review use security-review; for test quality use test-review.
license: MIT
compatibility: opencode
metadata:
  audience: developers
  category: review
---

# Code review

A review is an argument about whether a change is correct and safe to keep. Every
finding must survive re-reading the code: one confident false positive costs more trust
than ten nits.

Report only. Do not edit files unless the user asks for fixes - then offer them after
the report.

## 1. Establish the target

Ask only if genuinely ambiguous; infer from the repo otherwise.

- Uncommitted work: `git status`, `git diff`, `git diff --staged`
- Branch vs base: `git merge-base HEAD origin/HEAD`, then `git diff <base>...HEAD`
- PR/MR: `gh pr view <n>` and `gh pr diff <n>` (GitLab: `glab mr view <n>`, `glab mr diff <n>`)
- Files or pasted code: read them fully

Read the commit history too (`git log --oneline <base>..HEAD`): the author's intent is
the context you judge the diff against.

## 2. Read past the diff

Review the change in its habitat, not in isolation:

- Full files around every hunk, not just changed lines
- Callers and dependents of changed functions (`grep` the symbol)
- Types, interfaces, config, migrations and docs the change touches
- Existing tests for this area

Hunk-only review produces false positives ("this variable is unused" - it is used
below the hunk).

## 3. Hunt for problems

**Correctness**

- Boundary conditions: empty, one, many, max, null/None, zero, negative
- Off-by-one in loops, slices, ranges, pagination
- Error paths: swallowed exceptions, wrong error type/message, state left inconsistent after failure
- Resource cleanup on every path (files, connections, locks) - prefer the language's scoped construct
- Concurrency: shared mutable state, races, check-then-act, unawaited futures, lock ordering
- State mutation: aliasing, shared defaults, mutation of inputs
- API contracts: return types, optionality, backwards compatibility
- Migrations and config defaults: does existing data still work?

**Design**

- Does it solve the actual problem or a nearby one?
- Duplication of something that already exists elsewhere - reuse before adding
- Abstraction level: too clever, or copy-paste that wants a helper
- Naming that lies about behavior

**Tests** (deeper pass: test-review skill)

- Is the new behavior tested? Do tests cover edge and error cases?
- Would the tests fail if the code were wrong?

**Performance** - only with evidence: unbounded growth, N+1 queries, work in a hot
loop, quadratic algorithms on user-sized input. Otherwise raise it as a question, not
a finding.

## 4. Verify every finding

Before writing it down:

- Re-read the exact lines and their surroundings
- Check types/imports/runtime behavior: would it actually fail, or does something else handle it?
- Consider whether it is intentional (test fixture, generated code, existing pattern)
- If you cannot tell, downgrade it to a question for the author instead of asserting a bug

## 5. Severity

- **Blocker** - broken behavior on a realistic path, data loss, security issue, build/test failure
- **Major** - real risk or flawed design; should be fixed before merge
- **Minor** - worth fixing eventually
- **Nit** - taste; mark it clearly optional

## 6. Report

Verdict first, then a summary, then findings ordered by severity, each with `file:line`.

```markdown
## Verdict: approve | approve with comments | request changes

2-3 sentences: what the change does, overall quality, biggest concern.

### Blockers
1. `path/file.py:42` - what is wrong
   Why: the failure scenario
   Fix: suggested change (code snippet if short)

### Major
...

### Minor / Nits
...

### Questions
- things that depend on intent you cannot infer
```

Close by offering the next step, e.g. "Want me to fix the blockers?"
