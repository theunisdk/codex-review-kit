# codex-review-kit

A multi-lens pre-PR code-review pipeline: six narrow, parallel Codex review
passes over a branch diff, merged into structured findings, adjudicated by
Claude Code, gated by CodeRabbit on the PR — or, in a repo that declares
`CodeRabbit: none`, by the adjudicated `/review` verdict itself.

This repository is the **hub**. Consuming repos are spokes: they vendor the
shared machinery via `scripts/review-update.sh` and keep their own rubric,
learnings, and stack wiring. Lessons learned in one repo route back here and
reach every other repo on its next sync. Each new release reaches a spoke as a
weekly sync PR, opened by the workflow `--init` seeds; a human merges it (see
[REVIEW.md](REVIEW.md#install)).

- **[REVIEW.md](REVIEW.md)** — what the kit is, how it works, how to install it
- **[OPERATING.md](OPERATING.md)** — proving the pipeline works, and its quiet failure modes

## Install into a repo

In Claude Code, say `/review-onboard` (or use the `review-kit-install` skill) —
it bootstraps the files and does the adaptation properly. By hand:

```bash
# The clone supplies the updater; it installs the hub's latest release tag.
# Add --local to install the clone's working tree instead (unreleased).
# Pull first: an updater from before v1.3.0 installs the working tree regardless.
git -C ~/dev/private/codex-review-kit pull --ff-only \
  && bash ~/dev/private/codex-review-kit/scripts/review-update.sh --init
./scripts/review-install.sh
```

A repo without CodeRabbit adds `--no-coderabbit` to both commands: the line
`CodeRabbit: none` goes into its root `AGENTS.md`, and no `.coderabbit.yaml` is
seeded (see [REVIEW.md](REVIEW.md#no-coderabbit)).

Without a local clone, use the pinned bootstrap in [REVIEW.md](REVIEW.md#install):
it fetches the hub's latest release tag — never the mutable `main` — and
prints the source and revision it installs. Set `REVIEW_KIT_REF` to a tag or
full commit SHA to pin harder; a branch name is refused.

## Tests

```bash
./tests/review-test.sh
```

Drives the real `scripts/review.sh` end-to-end in a throwaway git repo with a
stubbed `codex` on PATH — no network, no Codex login. CI runs it on every push.

## History

Extracted from [theunisdk/ai-dev](https://github.com/theunisdk/ai-dev)
(`codex-review-kit/`), where the kit's pre-split history lives.

## License

MIT
