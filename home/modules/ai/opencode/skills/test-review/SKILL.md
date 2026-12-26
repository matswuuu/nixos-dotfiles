---
name: test-review
description: Review tests and test changes for quality - coverage of the change, assertion strength, edge cases, determinism, isolation, mocking and flakiness. Use when the user asks about tests or coverage, whether tests are good, reviews a PR's test changes, debugs flaky CI, or runs /review on test files.
license: MIT
compatibility: opencode
metadata:
  audience: developers
  category: review
---

# Test review

A test earns its keep only if it **fails when the code is wrong**. Coverage percentage
is a proxy; the real question is whether a plausible bug would be caught.

Report only. Propose concrete tests (name + code sketch) instead of writing them,
unless the user asks for the implementation.

## 1. Context

- Find the framework and existing conventions for this repo (pytest, JUnit, vitest, ...)
- Read the tests being changed, the code under test, and the surrounding test files
- If the suite is fast and the environment allows, run the affected tests to see the
  baseline - but remember passing tests say nothing about whether they are good

## 2. Checklist

**Coverage of the change**

- Every new behavior has a test; every new branch, including error paths, has one
- Enumerate untested branches explicitly: boundaries, invalid input, failure of each dependency
- Changed behavior: were the old tests updated rather than deleted?

**Would it catch a bug?** (the core test)

- Mutation thinking: if I flipped a condition, removed a line, or returned the wrong
  value, which test would fail? If the answer is "none", the test is decorative
- Assert on observable behavior and outputs, not implementation details that refactoring
  will break anyway

**Structure & naming**

- Arrange / act / assert; one behavior per test
- Names describe the behavior and the condition ("rejects expired token"), not the method
- No logic in tests (loops, conditionals): each case should be visible
- Parameterized tests for input matrices instead of copy-paste

**Assertions**

- Specific expected values over truthiness (`assert result == [3, 1]` not `assert result`)
- No assertion-free tests
- Error cases assert the error type and relevant message, not just that *something* raised
- Beware snapshot-only tests: they catch changes, not correctness

**Edge cases**

- Empty, single element, boundary values, max size, null/None, invalid types
- Error and timeout paths; concurrent access where relevant

**Determinism**

- No `sleep` for synchronization - wait on a condition
- Real clock, randomness, network or ordering assumptions must be injected or seeded
- Unordered collections compared as sets, not as lists

**Isolation**

- No shared mutable state or test-order dependence; each test sets up its own fixtures
- Temp dirs and servers cleaned up; no leftover DB rows
- Tests runnable individually and in parallel

**Mocking**

- Never mock the thing under test; too many mocks means you test the mocks
- Prefer fakes at boundaries over deep mock chains
- Avoid asserting on mock interactions when you can assert on outcomes instead

**Flakiness & speed**

- Port collisions, fixed timeouts, race-prone async waits, retries hiding flakes
- Slow tests that will get skipped in practice; integration tests marked and separated

## 3. Severity

- **Blocker** - the change has no meaningful test, or a test is wrong/flaky in a way that hides bugs
- **Major** - important branch or error path untested; assertions too weak to catch regressions
- **Minor** - structure, naming, determinism improvements
- **Nit** - style

## 4. Report

```markdown
## Verdict: adequate | needs work | insufficient

One paragraph: what the tests cover and the biggest gap.

### Findings
1. `tests/test_users.py:30` - [MAJOR] the 404 branch is untested
   Why: a removed ownership check would still pass the suite
   Suggested test: test_get_user_other_owner_returns_404

### Missing tests
- empty input to parse_config -> returns defaults
- ...

### Proposed additions
```python
def test_rejects_expired_token():
    ...
```
```

Keep proposed tests short, real, and in the repo's own style and framework.
