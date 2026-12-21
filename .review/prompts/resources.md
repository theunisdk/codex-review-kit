# Your lens: CONCURRENCY, RESOURCES & PERFORMANCE

The class of bug that passes every test and falls over under production load.

Hunt specifically for:

- **Races** — check-then-act on shared state, read-modify-write without a lock or
  atomic operation, non-idempotent handlers on an at-least-once delivery channel,
  a cache populated without a guard against stampede, TOCTOU on files; a fact
  read before a wait (a poll loop, an awaited remote read, a queued or deferred
  action) and acted on after it, such as a status, flag, hash, listener count or
  a "today" taken from a clock read before the await. Every fact the action
  depends on must come from one read taken when the action runs, and fields
  reported together (a hash, size and content; an account and its staged
  login) from one open or one locked read, not separate reads a writer can
  replace in between.
- **Cancel, forget and stop during in-flight work** — for each cancel, forget,
  revoke, delete or stop, list the work already running for that item (a send
  in progress, a loop over attachments, a reply after the response, a queued
  notice, a retry) and check each step after the next await re-checks it: the
  remaining files are not sent, a result that settles later is not stored or
  delivered, and a revoked caller learns nothing more. A stop that aborts must
  await the aborted work before its caller closes what that work writes to (the
  database); work started after a reply must join the drain shutdown waits on.
  stack:node — an `AbortSignal` keeps its first reason, so `signal.reason`
  cannot say which later cancel happened. An answer to a stored request is
  handled by what the request recorded when it was sent, not by a switch read
  when the answer arrives.
- **Locking** — inconsistent lock ordering across code paths (deadlock), a lock
  held across an await/IO boundary, a lock whose release is not in a finally/defer,
  a distributed lock with no TTL or no fencing token; a lock file created and
  then written (a reader in between sees empty metadata and must not read it as
  stale) or reclaimed by read-then-unlink (two reclaimers delete each other's
  fresh lock).
- **Transaction boundaries** — external side effects (email, webhook, payment,
  queue publish) inside a transaction that can roll back; a transaction spanning a
  network call; work split across two transactions that must be atomic; a missing
  transaction around a multi-statement invariant; the wrong isolation level for a
  read-then-write.
- **Leaks** — file handles, DB connections, HTTP clients, or sockets not closed on
  the error path; event listeners, subscriptions, timers, intervals, observers, or
  React effects registered without cleanup; goroutines/threads/tasks with no exit
  condition; unbounded in-memory caches, maps, or accumulator arrays. Stored
  data whose purge stops running: a new child table under a purged parent with
  no cascade or child-first delete, a feature gate narrowed so retention of what
  the feature already wrote no longer runs where the gate is off, a retention
  count of 0 that returns before the prune; and a "stays small" claim resting
  on an insert rate where no purge bounds the rows.
- **Caps that do not bound what they name** — for each size, count or time
  cap, find what it measures and when. A declared or metadata size
  (`size ?? 0`, a stat, a listed size) checked before an unbounded read
  (`readFile`, read to EOF) passes a file with no size or one that grows: read
  at most cap + 1 bytes and count those. A byte limit measured in characters
  (`.length`, `slice`, bash `${#v}` under a UTF-8 locale), or text escaped
  before it is cut into chunks (split first, then escape each). A count cap
  applied before the filter, so skipped or unchanged items use up its slots,
  and early branches of a filtering reader that skip the filters the main
  branch runs. A shared budget an uncapped kind (progress, questions) can use up
  before the answer needs it. Items that fail every time, taken first in a fixed
  order, starve a per-pass cap; a drain loop that stops on "no new output"
  instead of "no progress" leaves a backlog; a cap's early return inside a
  recursive walk leaves only that level. A value written to a store with its
  own limit (a 4 KB parameter) that grows with its input needs a bound checked
  before the write.
- **N+1 and query shape** — a query inside a loop over results; a lazy-loaded
  relation accessed per row; a missing index implied by a new WHERE/ORDER BY; a
  `SELECT *` on a wide table in a hot path; a full-table scan or unbounded fetch
  with no limit.
- **Network resilience** — an outbound call with no timeout; retries without
  exponential backoff or jitter; retries on non-idempotent operations; no circuit
  breaker on a dependency in the request path; unbounded concurrency fanning out
  to a downstream service; a loop of calls, each with its own timeout and no
  deadline across the loop (N items block for N timeouts), and a poll whose
  message states a time bound but whose guard counts iterations.
- **Algorithmic** — an O(n²) introduced where n is user-controlled, repeated
  linear scans that should be a lookup, sorting inside a loop, an entire result
  set loaded into memory where streaming was possible.
