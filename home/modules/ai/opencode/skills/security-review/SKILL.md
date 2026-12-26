---
name: security-review
description: Audit code, diffs, dependencies or config for security vulnerabilities - injection, broken authz, secrets, crypto misuse, SSRF, path traversal, unsafe deserialization, supply chain. Use when the user asks for a security review or audit, asks whether code is safe, reviews auth/permissions/input handling/secrets/crypto, or the change touches untrusted input, even if they never say "security".
license: MIT
compatibility: opencode
metadata:
  audience: developers
  category: review
---

# Security review

A security finding is only useful if you can say **who** can do **what** and with
**what impact**. "This looks unsafe" is noise; "an anonymous caller can reach this
handler and the id from the URL is interpolated into the SQL, so they can read any
user's rows" is a finding.

Report only. Do not change code unless the user asks.

## 1. Scope and context

Same target discovery as a code review (uncommitted diff, branch, PR/MR, files):

- `git diff` / `git diff <base>...HEAD` / `gh pr diff <n>` / `glab mr diff <n>`
- Read full files around the hunks, plus callers, routes, middleware and config
- For dependency changes, look at the lockfile diff, not just the manifest

## 2. Map the attack surface first

Before scanning lines, answer:

- **Entry points**: HTTP handlers, RPC, CLI args, files, env vars, message queues, webhooks, sockets
- **Trust boundaries**: what crosses from untrusted to trusted? Where is input parsed?
- **Actors**: anonymous, logged-in user, admin, another service, local user
- **Assets**: user data, credentials, tokens, money, infrastructure, availability

Then walk each entry point to each asset and check where the data flows.

## 3. Checklist

**Input handling**

- Injection: SQL (string-built queries), shell (`subprocess`/`exec` with interpolation), template engines, LDAP, XPath, NoSQL, log injection
- XSS: unescaped output, `dangerouslySetInnerHTML`, raw HTML templates; CSRF on state-changing requests
- Path traversal: user-controlled path joins (`../`, absolute paths); always normalize and verify the final path stays inside the root
- Unsafe deserialization (`pickle`, `yaml.load`, Java `ObjectInputStream`, `Marshal`)
- SSRF: user-controlled URLs fetched server-side; block metadata addresses and internal ranges
- Open redirects, header injection, request smuggling via unchecked headers
- Uploads: type/size/path checks, served back safely

**Authentication & authorization**

- Every sensitive operation checks *both* authn and authz
- IDOR: object ids from the request used without an ownership check
- Missing checks on new routes/handlers; default-allow rather than default-deny
- Privilege escalation, role checks done client-side, JWT pitfalls (alg=none, unverified signatures, missing expiry/audience)
- Session handling: fixation, rotation on login, cookie flags (`HttpOnly`, `Secure`, `SameSite`)
- Timing side channels in token/password comparison (use constant-time compare)

**Secrets & data protection**

- Hardcoded credentials, tokens or private keys; secrets in logs, errors, URLs, or committed files
- Crypto misuse: weak algorithms (MD5/SHA1 for security, DES/RC4), ECB mode, static IV/nonce reuse, non-cryptographic RNG for tokens, password hashing without a KDF (argon2/bcrypt/scrypt)
- TLS verification disabled, permissive CORS (`*` with credentials), PII leaks in logs/metrics

**Filesystem, process & network**

- Command injection through shell strings; prefer argument lists
- TOCTOU races, symlink attacks, overly broad file permissions
- Runs as root / unnecessary privileges; containers with broad capabilities

**Dependencies & supply chain**

- New or bumped deps in the lockfile; typosquat-looking names; postinstall scripts
- Run the ecosystem audit when available (`npm audit`, `pip-audit`, `cargo audit`, `govulncheck`)

**Config & deployment**

- Debug mode, permissive defaults, exposed admin endpoints, missing rate limits on auth endpoints

## 4. For each finding

State:

- `file:line` and the vulnerable data flow (source -> sink)
- **Attack scenario**: actor, preconditions, steps, impact
- **Severity**: critical / high / medium / low - from exploitability x impact
- **Confirmed or suspected** - and what would confirm it
- **Remediation**: the minimal fix, plus defense in depth when cheap

Keep proof-of-concepts minimal and harmless (a payload that proves the issue, not a
weaponized exploit).

## 5. Report

```markdown
## Verdict: pass | pass with notes | changes required

Short risk summary and the attack surface you considered.

### Findings
1. [HIGH] `api/users.py:88` - SQL injection via `id`
   Flow: `GET /users/<id>` -> `id` -> f-string query
   Scenario: any logged-in user reads arbitrary tables
   Fix: parameterized query `cursor.execute("... WHERE id = %s", (id,))`

### Suspected / needs confirmation
- ...

### Checked and fine
- brief list, so the user knows what was covered
```

The "checked and fine" list matters: it distinguishes "audited and clean" from
"not looked at".
