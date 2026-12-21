#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# tune-status.sh — is /review-tune due in this clone? `scripts/review.sh
# --tune-status` runs it; the hub's scripts/review-status.sh runs the hub's copy
# inside each spoke. Run it from inside the repo.
#
#   bash scripts/lib/tune-status.sh [--explain]
#
# Prints one line on stdout, and with --explain each counted finding on stderr:
#   review-tune: due — …        exit 2
#   review-tune: not due — …    exit 0
#   review-tune: unknown — …    exit 1
#
# The rule is in REVIEW.md, "Feedback loops". It counts, since the last tune, what
# /review-tune can act on: each local REJECT row, once per branch however many
# verdicts repeat it, and never one the branch also fixed; and, only where
# CodeRabbit gates the repo, each CodeRabbit finding its author rejected that no
# lens raised. A track is due once it holds TUNE_DUE_MIN findings from at least
# two PRs: a class needs two PRs to recur.
#
# Env: TUNE_DUE_MIN (default 10).
# ---------------------------------------------------------------------------
set -uo pipefail

MIN="${TUNE_DUE_MIN:-10}"
case "$MIN" in ''|*[!0-9]*|0) MIN=10 ;; esac
EXPLAIN=0
case "${1:-}" in
  --explain) EXPLAIN=1 ;;
  '') ;;
  *) echo "review-tune: unknown — tune-status.sh takes only --explain, not '$1'"; exit 1 ;;
esac

unknown() { printf 'review-tune: unknown — %s\n' "$*"; exit 1; }

LIB="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)" || unknown "cannot locate scripts/lib"
command -v jq >/dev/null 2>&1 || unknown "jq is not on PATH, so the postmortem records cannot be read"
TOP="$(git rev-parse --show-toplevel 2>/dev/null)" || unknown "not inside a git work tree"
cd "$TOP" || unknown "cannot cd to $TOP"
COMMON="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" && [ -d "$COMMON" ] \
  || unknown "git cannot name this clone's common dir, so its review history cannot be found"
HIST="$COMMON/review-history"

if [ ! -e "$HIST" ] && [ ! -L "$HIST" ]; then
  echo "review-tune: not due — no review history in this clone yet"; exit 0
fi
[ -d "$HIST" ] && [ -r "$HIST" ] && [ -x "$HIST" ] || unknown "$HIST cannot be read"

# CodeRabbit findings count only where CodeRabbit gates the repo: there a class of
# them is a .coderabbit.yaml instruction the tune can propose. A repo that declares
# CodeRabbit: none has no such file to route them to.
CR=in-use
if [ -f "$LIB/common.sh" ]; then
  # shellcheck source=common.sh
  . "$LIB/common.sh" 2>/dev/null || unknown "cannot load $LIB/common.sh"
  coderabbit_declared
  case $? in
    0) CR=none ;;
    1) CR=in-use ;;
    *) unknown "$CR_DECL_BAD cannot be read, so whether CodeRabbit findings count is unknown" ;;
  esac
else
  unknown "$LIB/common.sh is missing"
fi

TMP="$(mktemp -d)" || unknown "no temp dir"
trap 'rm -rf "$TMP"' EXIT

# --- the last tune -----------------------------------------------------------
if [ -e "$HIST/tune-last" ] || [ -L "$HIST/tune-last" ]; then
  [ -f "$HIST/tune-last" ] || unknown "$HIST/tune-last is not a file"
  touch -r "$HIST/tune-last" "$TMP/ref" 2>/dev/null || unknown "cannot read the time of $HIST/tune-last"
  SINCE="the last tune on $(date -r "$HIST/tune-last" +%Y-%m-%d 2>/dev/null)"
else
  stamp="$(git log -1 --all --date=format-local:%Y%m%d%H%M.%S --format=%cd -- ':/.review/learnings.md' 2>/dev/null)" \
    || unknown "git log cannot read the history of .review/learnings.md"
  if [ -n "$stamp" ]; then
    touch -t "$stamp" "$TMP/ref" 2>/dev/null || unknown "cannot stamp the time of the last learnings.md commit"
    SINCE="the last learnings.md commit on $(date -r "$TMP/ref" +%Y-%m-%d 2>/dev/null) (never tuned)"
  else
    never_tuned_year=1970
    touch -t "${never_tuned_year}01010000" "$TMP/ref" 2>/dev/null || unknown "cannot create a reference time"
    SINCE="the start (never tuned)"
  fi
fi

# Each merged PR's merge time, from the squash "(#N)" or merge-commit subjects: a
# postmortem rewritten after the tune counts again only if its PR merged after it.
git log --all --date=format-local:%Y%m%d%H%M.%S --format='%cd %s' 2>/dev/null | awk '{
    if (match($0, /\(#[0-9]+\)$/)) p = substr($0, RSTART + 2, RLENGTH - 3)
    else if ($2 $3 $4 == "Mergepullrequest" && $5 ~ /^#[0-9]+$/) p = substr($5, 2); else next
    if (!(p in d)) d[p] = $1 } END { for (p in d) print p, d[p] }' > "$TMP/merged" \
  || unknown "git log cannot list the merged PRs"

find "$HIST" -maxdepth 1 -type f -newer "$TMP/ref" \
  \( -name 'code-*.md' -o -name 'spec-*.md' -o -name 'postmortem-pr*.md' \) > "$TMP/new" 2> "$TMP/find.err" \
  || unknown "cannot list $HIST: $(head -n1 "$TMP/find.err")"

# --- verdicts: one line per row, tab-separated ---------------------------------
#   R|F <tab> mode <tab> branch <tab> file <tab> finding — a REJECT or a FIX row
#   N <tab> mode <tab> branch <tab> <file>#<k> <tab> <n> — verdict k has no table: n rejected
# A file may hold several verdicts, each from its own header line on. A "Same as
# Fn" row repeats a row of its own table: it counts only when Fn was not counted.
VERDICT_AWK='
function norm(s) { s = tolower(s); gsub(/`/, "", s); gsub(/[^a-z0-9]+/, " ", s); gsub(/^ +| +$/, "", s); return s }
function flush(   i, q) {
  if (!open) return
  if (!t && !g) bad = 1
  if (!t && s > 0) printf "N\t%s\t%s\t%s#%d\t%d\n", mode, br, name, k, s
  for (i = 1; i <= m; i++) if (!(pend[i] in row)) { split(pd[i], q, SUBSEP); printf "R\t%s\t%s\t%s\tsame as %s\n", mode, br, q[1], tolower(q[2]) }
  split("", row); split("", pend); split("", pd); m = t = g = s = fc = fl = 0; open = 0
}
split($0, h, " — ") >= 3 && h[1] ~ /^# (Review|Spec) verdict$/ {
  flush(); open = 1; k++; mode = (h[1] ~ /Spec/) ? "spec" : "code"; br = h[2]; next }
!open { open = 1; k++; mode = (name ~ /^spec-/) ? "spec" : "code"; br = "?" name }
/^Lenses:.*spec-/ { mode = "spec" }
/^\|/ { n = split($0, c, "|"); for (i = 2; i < n; i++) gsub(/^ +| +$/, "", c[i]) }
/^\|/ && c[2] == "ID" { fc = fl = 0
  for (i = 3; i < n; i++) { if (c[i] == "Finding") fc = i; if (c[i] ~ /^(File|Where)/) fl = i }
  if (fc) { t = 1; tb++ } next }
!/^\|/ { fc = 0 }
/^\|/ && fc {
  d = ""; for (j = fc + 1; j < n; j++) if (c[j] ~ /^(REJECT|FIX)/) { d = substr(c[j], 1, 1); break }
  if (d == "") next
  x = fl ? c[fl] : ""; sub(/:[0-9].*$/, "", x)
  if (match(tolower(c[fc]), /^(the )?same as [a-z]*[0-9]+/)) {
    y = substr(tolower(c[fc]), RSTART, RLENGTH); sub(/.* /, "", y)
    if (d == "R") { pend[++m] = tb SUBSEP y; pd[m] = x SUBSEP c[2] }
    next
  }
  row[tb, tolower(c[2])] = 1
  printf "%s\t%s\t%s\t%s\t%s\n", d, mode, br, x, norm(c[fc])
}
match($0, /[0-9]+ rejected/) { s += substr($0, RSTART, RLENGTH) + 0; g = 1 }
END { flush(); if (bad || !k) exit 3 }'

: > "$TMP/rows"; : > "$TMP/cr"
while IFS= read -r f; do
  b="${f##*/}"
  [ -r "$f" ] || unknown "$b in $HIST cannot be read"
  case "$b" in
    postmortem-pr*)
      pr="${b#postmortem-pr}"; pr="${pr%.md}"
      merged="$(awk -v p="$pr" '$1 == p { print $2; exit }' "$TMP/merged")"
      if [ -n "$merged" ]; then
        touch -t "$merged" "$TMP/pr" 2>/dev/null || unknown "cannot stamp PR #$pr's merge time"
        [ "$TMP/pr" -nt "$TMP/ref" ] || continue
      fi
      [ "$CR" = in-use ] || continue
      awk '/^```json[[:space:]]*$/ { on = 1; buf = ""; next } on && /^```[[:space:]]*$/ { on = 0; last = buf; next }
           on { buf = buf $0 "\n" } END { printf "%s", last }' "$f" > "$TMP/rec.json" \
        || unknown "cannot read $b"
      jq -e '.schema == "review-postmortem/v1"' "$TMP/rec.json" >/dev/null 2>&1 \
        || unknown "$b holds no readable review-postmortem/v1 record"
      jq -r --arg pr "$pr" '
        def norm: ascii_downcase | gsub("[^a-z0-9]+"; " ") | gsub("^ +| +$"; "");
        (.findings // [])[] | select(.author == "rejected" and (.local_id == null))
        | [$pr, (.file // ""), ((.summary // .url // "") | norm)] | @tsv' "$TMP/rec.json" >> "$TMP/cr" \
        || unknown "cannot read the findings of $b"
      ;;
    *)
      awk -v name="$b" "$VERDICT_AWK" "$f" >> "$TMP/rows"; rc=$?
      case "$rc" in
        0) ;;
        3) unknown "$b has neither a findings table nor an 'N rejected' count, so its rejections cannot be counted — read it, then run /review-tune or move it out of $HIST" ;;
        *) unknown "cannot parse $b" ;;
      esac
      ;;
  esac
done < "$TMP/new"

# --- count -----------------------------------------------------------------------
# A rejection counts once per mode, branch, file and wording, and not at all when
# the branch fixed the same finding in another verdict: what was fixed is no class
# to suppress.
# Each line of $TMP/local: how many rejections it stands for, then its key.
awk -F'\t' '
  $1 == "F" { fixed[$2 FS $3 FS $4 FS $5] = 1; next }
  $1 == "R" { k = $2 FS $3 FS $4 FS $5; if (!(k in seen)) { seen[k] = 1; w[k] = 1; ord[++n] = k } next }
  $1 == "N" { k = $2 FS $3 FS $4; if (!(k in seen)) { seen[k] = 1; w[k] = $5; ord[++n] = k } }
  END { for (i = 1; i <= n; i++) if (!(ord[i] in fixed)) print w[ord[i]] FS ord[i] }' "$TMP/rows" > "$TMP/local" \
  || unknown "cannot count the local rejections"
sort -u "$TMP/cr" > "$TMP/cr.u" || unknown "cannot count the CodeRabbit rejections"

L="$(awk -F'\t' '{ n += $1 } END { print n + 0 }' "$TMP/local")"; LP="$(cut -f3 "$TMP/local" | sort -u | grep -c .)"
C="$(grep -c . < "$TMP/cr.u")";  CP="$(cut -f1 "$TMP/cr.u" | sort -u | grep -c .)"

if [ "$EXPLAIN" = 1 ]; then
  { echo "local rejections (count, mode, branch, file, finding):"; sed 's/^/  /' "$TMP/local"
    if [ "$CR" = in-use ]; then echo "CodeRabbit findings rejected by the author (PR, file, finding):"; sed 's/^/  /' "$TMP/cr.u"
    else echo "CodeRabbit findings: not counted — the repo declares CodeRabbit: none"; fi; } >&2
fi

prs() { [ "$1" = 1 ] && echo "1 PR" || echo "$1 PRs"; }
TRACKS="$L local rejections from $(prs "$LP")"
[ "$CR" = in-use ] && TRACKS="$TRACKS, $C CodeRabbit findings rejected from $(prs "$CP")"
if { [ "$L" -ge "$MIN" ] && [ "$LP" -ge 2 ]; } || { [ "$CR" = in-use ] && [ "$C" -ge "$MIN" ] && [ "$CP" -ge 2 ]; }; then
  echo "review-tune: due — $TRACKS since $SINCE; run /review-tune"; exit 2
fi
RULE="due at $MIN from 2+ PRs"; [ "$CR" = in-use ] && RULE="$RULE in either"
echo "review-tune: not due — $TRACKS since $SINCE ($RULE)"
exit 0
