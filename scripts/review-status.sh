#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# review-status.sh — the review kit's rollout across spokes, one row each.
# Hub only: it is never synced.
#
#   ./scripts/review-status.sh <spoke>...
#   ./scripts/review-status.sh --roots ~/dev/private ~/dev/noldor
#
# --roots finds each clone with a .review/kit-version one level below a root.
# A row: the installed release (marked when behind the hub's latest tag), the
# open sync PR and how long it has been open, the spoke's /review-tune status
# (the hub's scripts/lib/tune-status.sh, run inside the spoke, so a spoke on an
# older kit is judged by the current rule), the last tune, and the newest
# verdict and postmortem in its review history. At most one gh call per spoke;
# a cell that cannot be read says `unknown`, never a blank or a zero.
#
# Exit codes: 0 the table was printed · 64 usage
# Env: REVIEW_KIT_URL (the hub to read the latest tag from; the updater's default),
# REVIEW_SYNC_BRANCH (the sync PR's branch, as review-sync.sh reads it; default
# review-kit-sync), REVIEW_STATUS_TIMEOUT (seconds each network lookup may take
# before its cell says unknown; default 30).
# ---------------------------------------------------------------------------
set -uo pipefail

KIT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)" || { echo "error: cannot locate the hub" >&2; exit 1; }
usage() { sed -n '5,6p' "$0" | sed 's/^# *//' >&2; exit 64; }

SPOKES=()
if [ "${1:-}" = --roots ]; then
  shift; [ $# -gt 0 ] || usage
  for root in "$@"; do
    [ -d "$root" ] || { echo "error: no such directory: $root" >&2; exit 64; }
    for d in "$root"/*/; do
      d="${d%/}"; [ -f "$d/.review/kit-version" ] && SPOKES+=("$d")
    done
  done
else
  [ $# -gt 0 ] || usage
  case "$1" in -*) usage ;; esac
  SPOKES=("$@")
fi

# shellcheck source=lib/common.sh
. "$KIT/scripts/lib/common.sh"
BRANCH="${REVIEW_SYNC_BRANCH:-review-kit-sync}"
WAIT="${REVIEW_STATUS_TIMEOUT:-30}"
case "$WAIT" in ''|*[!0-9]*|0) WAIT=30 ;; esac
export GIT_TERMINAL_PROMPT=0 GH_PROMPT_DISABLED=1

TMP="$(mktemp -d)" || { echo "error: no temp dir" >&2; exit 1; }
trap 'rm -rf "$TMP"' EXIT
# lookup <out> <cmd>… — cmd's stdout into <out>, in a process group of its own, so a
# lookup past WAIT seconds is stopped with every process it started (git's transport).
# A subshell with no stderr: bash 3.2 reports a killed job on stderr.
lookup() (
  out="$1"; waited=0; shift
  exec 2>/dev/null
  set -m; "$@" > "$out" & pid=$!; set +m
  while kill -0 "$pid"; do
    if [ "$waited" -ge "$WAIT" ]; then
      kill -TERM -- "-$pid"; sleep 1; kill -KILL -- "-$pid"
      wait "$pid"; exit 124
    fi
    sleep 1; waited=$((waited + 1))
  done
  wait "$pid"
)
lookup "$TMP/latest" bash "$KIT/scripts/review-update.sh" --latest-release
LATEST="$(head -n1 "$TMP/latest" | grep -Ex 'v[0-9]+\.[0-9]+\.[0-9]+')" || LATEST=""

fdate() { date -r "$1" +%Y-%m-%d 2>/dev/null || echo unknown; }
newest() { # newest <dir> <glob>… — the date of the newest matching file, or none
  local dir="$1" best="" f g; shift
  for g in "$@"; do
    for f in "$dir"/$g; do
      [ -f "$f" ] || continue
      { [ -z "$best" ] || [ "$f" -nt "$best" ]; } && best="$f"
    done
  done
  if [ -n "$best" ]; then fdate "$best"; else echo none; fi
}

ROW='%-14s %-18s %-16s %-9s %-15s %-11s %s\n'
printf 'hub latest release: %s\n\n' "${LATEST:-unknown}"
# shellcheck disable=SC2059
printf "$ROW" SPOKE KIT 'SYNC PR' TUNE 'LAST TUNE' VERDICT POSTMORTEM

for spoke in "${SPOKES[@]}"; do
  name="${spoke%/}"; name="${name##*/}"
  if [ ! -d "$spoke" ] || ! git -C "$spoke" rev-parse --git-dir >/dev/null 2>&1; then
    # shellcheck disable=SC2059
    printf "$ROW" "$name" 'unknown (no repo)' unknown unknown unknown unknown unknown
    continue
  fi

  kit=unknown
  if [ -r "$spoke/.review/kit-version" ]; then
    kit="$(sed -n 's/^release: //p' "$spoke/.review/kit-version" | head -n1)"
    [ -n "$kit" ] || kit="$(sed -n 's/^ref: //p' "$spoke/.review/kit-version" | head -n1 | cut -c1-12)"
    [ -n "$kit" ] || kit=unknown
  fi
  if [ -n "$LATEST" ] && printf '%s\n' "$kit" | grep -Eqx 'v[0-9]+\.[0-9]+\.[0-9]+'; then
    if [ "$kit" = "$LATEST" ]; then :
    elif release_older "$kit" "$LATEST"; then kit="$kit (behind)"
    else kit="$kit (ahead)"; fi
  fi

  pr=unknown
  : > "$TMP/pr"
  ( cd "$spoke" && lookup "$TMP/pr" gh pr list --head "$BRANCH" --state open --json number,createdAt,isCrossRepository \
    --jq '[.[] | select(.isCrossRepository | not)] | if length == 0 then "none"
      else .[0] | "#\(.number) \(((now - (.createdAt | fromdateiso8601)) / 86400) | floor)d" end' ) \
    && out="$(head -n1 "$TMP/pr")" && [ -n "$out" ] && pr="$out"

  tune="$(cd "$spoke" && bash "$KIT/scripts/lib/tune-status.sh" 2>/dev/null)"
  case "$tune" in
    'review-tune: due'*) tune=due ;;
    'review-tune: not due'*) tune='not due' ;;
    *) tune=unknown ;;
  esac

  hist=""
  common="$(git -C "$spoke" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" && hist="$common/review-history"
  if [ -z "$hist" ]; then
    last=unknown; verdict=unknown; pm=unknown
  elif [ -d "$hist" ] && [ -r "$hist" ] && [ -x "$hist" ]; then
    if [ -e "$hist/tune-last" ]; then last="$(fdate "$hist/tune-last")"; else last=never; fi
    verdict="$(newest "$hist" 'code-*.md' 'spec-*.md')"
    pm="$(newest "$hist" 'postmortem-pr*.md')"
  elif [ ! -e "$hist" ]; then
    last=never; verdict=none; pm=none
  else
    last=unknown; verdict=unknown; pm=unknown
  fi
  # shellcheck disable=SC2059
  printf "$ROW" "$name" "$kit" "$pr" "$tune" "$last" "$verdict" "$pm"
done
exit 0
