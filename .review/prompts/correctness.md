# Your lens: CORRECTNESS

Does this code do what it is supposed to do, on every input it can actually receive?

Hunt specifically for:

- **Logic inversions and boundaries** — `<` vs `<=`, off-by-one in slices, ranges,
  and pagination, inverted guard clauses, `&&` where `||` was meant, De Morgan
  mistakes in refactored conditionals; a remote list read as complete or
  ordered: an unpaginated read beside sibling reads that paginate (many list
  APIs return one page by default), or a cap or cursor that keeps or skips
  items by position. Check the order and completeness hold on the items kept
  and on their boundary neighbour, and fail rather than advance when they do not.
- **Null / undefined / empty** — a value that became optional but is dereferenced
  unconditionally; empty collection treated as failure or vice versa; default
  values that are falsy (`0`, `""`, `false`) silently replaced by `||` fallbacks;
  a count or list reported as zero or "none" when its source failed to read or
  parse — unknown is not empty; a read of config, a credential or remote state
  whose outcomes (absent, present but invalid, unreachable, explicitly empty)
  collapse into one result, message or exit code: list them at each read and
  check each gets its own, so an invalid value never reads as a missing one.
- **Error paths that swallow** — bare catch blocks, `except: pass`, errors logged
  and then execution continuing with corrupt state, promises without rejection
  handling, errors converted to a sentinel value the caller never checks; a
  remote write that threw treated as not having happened ("nothing changed", or a
  rollback) when it can fail after the server committed; a write or restart whose
  returned count, exit status or flag goes unread before a message, redirect or
  next step that presumes it changed a row or ran (zero rows or a non-zero exit
  is then a failure, not a no-op). To find them, list each call in the changed
  code whose return value is discarded (a bare statement, an `await` alone, a
  release or cleanup inside a catch or finally) and check what it returns.
- **Failure that reads as success** — a call that succeeds while it reports
  per-item failure: a 2xx whose body lists rejections (`rejectedLogEventsInfo`,
  `FailedEntryCount`, `UnprocessedItems`, a batch read's `InvalidParameters`
  beside `Parameters`) — read the failure fields, not only the success list. A
  probe whose failure lands on one of its answers: a failed `systemctl show`
  read as "stopped", an unreadable file or registry as "none", a poll that
  treats a non-terminal state it did not list (`Cancelling`) as final. In shell,
  a failure that never reaches the exit status: `|| true`, `local v=$(cmd)`, a
  pipeline without `pipefail`, a `case` with no `*)`, and any test before the
  last in an `a && b && c` guard under `set -e` (only the last can stop the
  script; write `|| exit`). A step that later steps depend on (a startup
  recovery, a stop before a delete, a wall before a start) whose failure is
  only logged while those steps run anyway; a sweep that reports silence
  ("no answer", "timed out") before applying outcomes it can already read.
- **Error paths that throw** — for each catch, error handler and failure branch,
  ask what it can throw itself: `.message` read off a thrown non-Error (`null`,
  a string; use `e instanceof Error ? e.message : String(e)`), a failure reply
  built through the helper or filter that just threw, a formatter
  (`toISOString`, `JSON.parse`, a field of a null body) applied to the bad value
  that caused the failure, an aggregate (status, health, doctor) where one
  probe's throw replaces the whole answer instead of failing its own row. A
  function documented as never rejecting, or a route that promises a coded error
  body, must catch every await inside it: a throw that reaches the generic
  handler breaks the contract. stack:node — an EventEmitter (child process,
  socket, stream) whose `'error'` listener is attached after a step that can
  throw or return early ends the process when it emits. One `try` around
  several independently committed steps: a later throw skips the earlier steps'
  follow-up (checkpoint, cursor advance, per-item mark, notice).
- **Async ordering** — missing `await`, fire-and-forget calls whose result is
  needed, `Promise.all` where sequential ordering was required, `forEach` with an
  async callback, cleanup that runs before the work it is cleaning up after.
- **State machines and lifecycle** — a new state or branch added without handling
  every transition into or out of it; early returns that skip required teardown.
  For a step that can run again (a retry loop, a re-run of a script documented
  as safe to re-run, a deploy after a partial failure), trace what the second
  run does with what the first left: costly work before the commit point
  repeats, a backup named only by its target is overwritten, a state or failure
  file reset at the start erases the earlier outcome, an "unchanged, nothing to
  do" path skips a side effect (a reload, a flush) the first run died before,
  and a step that can fail, placed before the steps the system cannot run
  without, leaves it down. A replace that moves the old copy aside must put it
  back on failure or interruption; a restore writes a temporary file and
  publishes it by rename, so "the file exists" never stands for "written whole";
  and cleanup removes only what this run created (`EEXIST` is another writer's).
- **Data representation** — money in floats, timezone-naive datetimes compared to
  aware ones, UTC vs local drift, integer division, silent truncation, precision
  loss on serialisation, string comparison of version numbers; a key, lock, file
  or variable name built by joining or normalising parts (a separator the parts
  may themselves contain, case-folding) so two distinct inputs share one name;
  a create path and its read or remove path that derive the same resource's
  location from different sources, so they can name different resources; a
  caller-named output path that can name one of the command's own inputs (an
  export over the database it reads), or two inputs that map to one output.
- **Source precedence** — when a value can be set in several places (a flag, an
  env var, a stored credential, a config default, several tfvars or env files),
  compare the code's order with the order the consuming tool really applies: an
  explicit per-invocation source wins over a stored one, a later assignment or
  an auto-loaded file overrides the one the change edited, and the caller's own
  environment must not leak into a prediction of another process's config.
- **Gates that pass on the wrong input** — for each check whose pass the code
  treats as proof (a freshness or approval gate, a validator, an allow or deny
  match, an error class the caller accepts as "expected"), name one input where
  the property is false and the check still passes: an identifier matched
  anywhere in a document instead of in its field, an empty list that runs no
  check, a catch-all error class standing in for the specific one. A filter
  that runs before the check (private-only, active-only, first page, one role of
  several) exempts everything it drops, and a pattern scanner trusted to enforce
  a rule must cover every form its subject takes (each fetching element and
  attribute, quoting form and escape). A doc, findings note or test suite that
  says a check proves a property proves only what the check could fail on:
  compare each such claim with what the check asserts.
- **Caller contract drift** — a changed return shape, thrown-vs-returned error, or
  newly nullable field that existing callers do not handle. Trace the callers.
- **Validation and regex** — unanchored patterns used for validation,
  catastrophic backtracking, greedy quantifiers on user input, missing escapes;
  a validator that admits values its rule excludes: a date pattern that accepts
  02-30 (round-trip it through a calendar), a timestamp checked by shape and
  then compared (`Date.parse` gives `NaN` and every comparison with `NaN` is
  false, so `now - t > max` reads it as fresh), a length counted in UTF-16 units
  where the rule means characters, a one-line check that misses U+2028, U+2029
  and U+0085, a digit check that admits leading zeros or overflowing values. In
  a hand-rolled argv parser, a value-taking flag given last (`argv[++i]` past
  the end) must be a usage error, not its default, and `--flag=value` and
  leftover tokens must be parsed or refused, never ignored.
- **Copy-paste artefacts** — a duplicated block where one variable was not updated.
- **Operator-facing procedures** — when the diff contains steps a human will follow
  (setup, deploy, runbook, troubleshooting), check that they *execute*, not merely
  that they are true. Run them in your head as a first-time reader: a value copied
  out of a command's real output carries that output's formatting (trailing dots on
  fully-qualified names, quotes, units, wrapped lines); a step naming one cause for
  a symptom that has several sends the reader down one branch and stops them
  looking; and a prerequisite stated only further down the page is not stated at the
  moment it is needed. Each command must run as written when copied (two commands
  joined by ` | ` or `&&` as shorthand read as one pipeline); a step that takes the
  first item of a list (`.x[0]`, `head -1`) fails on an empty one; a repair hint's
  suggested value must pass the checks that follow it; and a recipe or example must
  carry every field a mandatory rule in the same document requires. Trace each
  route of a runbook on its own: every placeholder it uses is set within it,
  every download of secret or private data is deleted, a restore into a live
  path checks the target first, and a pass/fail list covers every outcome. A
  recovery, rollback or turn-off procedure must leave the system protected:
  compare it line by line with the forward procedure, so each grant it added is
  revoked and each protection it removed is restored. When it orders two
  services, name each queue between them and check the steps drain it or wait
  out its expiry before the second side goes back to its old limits.
