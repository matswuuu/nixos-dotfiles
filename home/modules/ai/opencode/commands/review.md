---
description: Review current changes, a PR/MR, files or pasted code and report findings
---

Review the target below using the review skills. Report only - do not modify code
unless I explicitly ask for fixes.

Target: $ARGUMENTS

If no target is given, review the uncommitted changes (`git diff` + `git diff --staged`);
if the tree is clean, review the current branch against its merge base with the default branch.

- Always load the `code-review` skill and follow it.
- Also load `security-review` when the target touches untrusted input, auth, secrets,
  crypto, dependencies or file/network I/O, or when I ask about security.
- Also load `test-review` when the change includes tests or I ask about coverage,
  flakiness or test quality.

Produce one combined report: verdict, short summary, then findings from all loaded
skills ordered by severity, each tagged with the review it came from.
