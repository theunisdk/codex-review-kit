# Your lens: SECURITY & DATA EXPOSURE

Assume a motivated attacker who has read this diff.

Hunt specifically for:

- **Authorisation gaps** — a new endpoint, route, handler, GraphQL resolver, or
  RPC method with no authz check, or a check that verifies authentication but not
  ownership. Compare against the authz pattern used by sibling handlers: if
  neighbours check and this one does not, that is a finding. An identity or
  bound taken from what the caller sends (a caller id, tenant or origin field, a
  token header that is present but not verified for signature, issuer, audience
  and expiry) bounds nothing once a credential leaks: check what the server
  verifies, in code and in a design doc's claims alike.
- **IDOR / horizontal escalation** — an identifier taken from the request and used
  to fetch a record without scoping the query to the caller's tenant or user.
- **Injection** — string-built SQL, NoSQL operator injection from user-controlled
  objects, shell command construction, template injection, LDAP, XPath, unsafe
  deserialisation (pickle, YAML unsafe load, Java native), prototype pollution.
- **SSRF and path traversal** — user-supplied URLs fetched server-side, user input
  reaching file paths, archive extraction without path sanitisation.
- **Paths another writer can change** — for each path the code checks (lstat,
  realpath, a containment test, a `[ -f ]`) and then uses, list what runs
  between the check and the use: an await, a second open by name, a spawn of
  the configured spelling instead of the resolved one, a recursive `mkdir` that
  runs before the check. Anyone who can write any component can swap in a
  symlink there, and `O_NOFOLLOW` guards only the last component: use or
  re-check the opened descriptor. A containment test between two roots must
  refuse overlap both ways (A inside B and B inside A). `[ -f ]` and `[ -d ]`
  read a dangling link as absent, so a refusal keyed on them never sees it.
- **Privileged code on a lower-privilege tree** — a root unit, setup or backup
  script, or helper that reads, writes, runs or hands on a file in a directory
  a lower-privilege uid can write (a workspace, an output folder, a tree its
  `npm ci` or build can change) follows that uid's links and runs its code.
  Check every privileged reader and runner of such paths, not only the writers.
  A directory chowned to a uid while other processes of that uid still run is
  reachable through `/proc/<pid>/root` and `/proc/<pid>/cwd`, whatever mount
  namespace it sits in: create it root-owned and hand it over last.
- **Secrets and PII** — credentials, tokens, or keys in source, config, or test
  fixtures; secrets or personal data written to logs, error messages, telemetry,
  or returned in API error responses; over-broad serialisers that leak fields;
  a sanitiser or redaction guard that covers only part of what it protects:
  caller-supplied keys copied or looked up unchecked (no bound, no redaction, no
  own-property guard) while only the values are sanitised, or a redaction or
  size check run over the joined output instead of on each segment before the
  join, so one segment's result stands in for another's. List every form the
  secret takes on its way to each sink and check the scrub matches it there:
  nested deeper than a fixed-depth path rule reaches, escaped inside serialized
  output, containing another secret replaced first (replace the longest first),
  a URL's userinfo that is a bare token, a value that exists only once the parts
  are joined, and content stored before the filter that guards its delivery runs.
  An error, log line or refusal that quotes the input it rejects repeats the
  secret: a check for a credential-bearing name must run before any other check
  whose message quotes the name.
- **Crypto misuse** — hand-rolled crypto, ECB mode, static or reused IVs, weak
  hashes for passwords, non-constant-time comparison of secrets, predictable
  randomness (`Math.random`, unseeded PRNG) used for tokens, IDs, or nonces.
- **Web surface** — CORS widened to `*` or reflecting Origin, missing CSRF
  protection on state-changing routes, cookies without HttpOnly/Secure/SameSite,
  `dangerouslySetInnerHTML` / `innerHTML` with untrusted data, open redirects; a
  single-use token, nonce or link consumed or reset by an event other than its
  use (a mail scanner prefetching a one-click link, a reset on an error returned
  before the server read the token).
- **Permission rules and command filters** — for each allow rule, wildcard
  grant or argv filter the diff adds or relies on, list what else it admits: a
  destructive subcommand under `tool *`, a wrapper that runs its arguments
  (`pnpm exec`, `npx`, `env`, `bash -c`, `xargs`) and so steps around an ask or
  deny rule, an alternate spelling of a flag (`-xVALUE`, `--opt=VALUE`, a config
  override) that a deny-list misses. CI token permissions granted for the whole
  workflow instead of the job that needs them, and a script or action fetched at
  a mutable ref (a branch, a `@v4` tag) and run with write credentials, or run
  after its download failed, are findings.
- **Isolation and grant checks that prove less than they claim** — a probe set,
  smoke test or verification step reported as proof of isolation or of a grant:
  list every way to reach the resource (recursive, list, batch and history reads
  beside the direct get) and check each is probed, and check that the expected
  result could not come from elsewhere (a public resource any credential can
  read, a default that already allows it).
- **Missing limits** — no rate limit, no size cap on uploads or request bodies, no
  pagination cap, unbounded loop driven by user input (DoS surface).
- **Dependency and supply chain** — a newly added dependency doing something the
  change did not need, a pinned version loosened, a postinstall script.

Report the exploit path concretely: what an attacker sends, and what they get.
