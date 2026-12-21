<!--
Kit-wide review memory, shared by EVERY repo that syncs this kit. Injected into
every lens prompt ahead of the repo's own learnings.md.

What belongs here: lessons that hold in any repo (generic review blind spots)
or in any repo on a given stack (mark with a "stack:" prefix). What does NOT:
anything naming a repo, a client, a schema, or an incident — that goes in the
repo's own .review/learnings.md and never leaves it. This file lives in a
PUBLIC repository; write accordingly.

Same hygiene as learnings.md: short entries, prune stale ones, consolidate
before this file dilutes the prompts it feeds.
-->

## SUPPRESS
- A finding that a change breaks already-installed clients, in-flight jobs, or
  rows written under the old behaviour is a false positive when the function,
  argument, field or state it names is absent from the target branch: it was
  added on this branch and has never shipped. Check the target branch (e.g.
  `git grep <name> origin/<default>`) before raising it. Scoped re-reviews diff
  against an intermediate branch commit, so branch-new code looks pre-existing there.
- When the branch is one task of a written multi-task plan and the PRs land in
  the plan's order, a finding that this diff documents, calls or relies on a
  command, check, file or behaviour that a later task of the same plan builds is
  not a defect of this diff. Open the plan before raising it: report it only when
  no task in the plan builds the missing piece, or the plan lets something deploy
  before it.

## WATCH
- stack:eslint9 — eslint 9 removed all non-core output formatters (`unix`,
  `compact`, …); tooling that passes `--format unix` fails silently under
  `2>/dev/null`. Check the analyzer report actually has an eslint section
  before assuming lint ran.
- stack:systemd — `PartOf=` propagates stop and restart, never start, and
  disabling a timer leaves its running service up. A `Requires=`/`After=` gate
  on a setup unit covers only what that unit has installed when the gate is
  met. A `-`-prefixed mount mask (`InaccessiblePaths=`, `BindPaths=`) over a
  path another service creates is skipped when absent at start and detached
  when that service recreates it. Teardown must reload away an `ExecStartPre=`
  before undoing what it re-applies, and delete unit files only after the stop
  succeeded. Judge units by `systemctl show`, not by parsing unit files.
- 2026-08-24: a guard checked only some inputs of what it protects: a
  conditional write rechecked the target row's own columns but not the counts
  from related tables the value was computed from, and a new writer of stored
  state left unchanged the field (an edit time, a version, a second completion
  flag) that a staleness guard or another completing path decides from. For
  each guard, list every input of the guarded value and every writer of each.
- 2026-08-24: a change that widens what a selector can return left downstream
  copy asserting the old narrower set — when a diff widens a selectable or
  returnable set, re-read every consumer of the selection for baked-in
  assumptions about the old shape.
- 2026-10-18: a "changed since shown?" guard compared a parsed summary, so two
  different unparseable values compared equal and a reset could overwrite the
  wrong one. A guard deciding whether data changed must compare the raw bytes
  or a version/ETag, not a lossy parse.
- 2026-11-16: docs, specs and messages stated an external system's facts from
  memory: our own safety margin named as the service's limit, a granted OAuth
  scope set equated with the APIs it reaches (a broad scope is accepted by
  sibling APIs too), a payload field assumed present where the reference marks it
  optional, an enum missing a documented alias. Check each limit, scope, field or
  value attributed to a third party against that party's documented value.
- 2026-11-16: values that must name the same thing were chosen independently: a
  credential and the host or endpoint it is sent to, an ARN beside a URL for one
  resource, a minted identity and the one expected. Find where each is chosen.
  When one path (a deploy script, a precondition on one resource) checks that
  they pair, every other path that picks them needs the same check, a sibling
  resource a change newly creates included, and a broker that hands out a
  credential from a store another party can re-provision checks the
  credential's identity first.
