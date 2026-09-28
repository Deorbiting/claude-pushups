#!/usr/bin/env bash
# Shared config, rep math and abuse lookup. Sourced by the hooks, `pu` and the statusline.
#
# Reps are priced in OUTPUT TOKENS, not wall-clock. Wall-clock bills you while
# nothing is happening — permission prompts, tool waits, you making a coffee.
# Output tokens only move when work actually happens.
#
# NOT input or cache tokens: cache_read is ~20k-500k per turn and grows with
# conversation length, so debt would explode the longer you talk. Output tokens
# are the honest "work done" signal.
#
# Divisors below are calibrated against ~600 real turns: median turn ~2.8k
# output tokens, p90 ~25k, worst seen 163k.

PU_SELF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PU_DIR="${PU_HOME:-$HOME/.claude/pushups}"
PU_LEDGER="$PU_DIR/ledger"

# Abuse lives in data, not code: "tier|kind|text", tier "*" applies to all.
# A talk.txt in the state dir overrides the shipped one, so `git pull` never
# clobbers your own lines.
PU_TALK="$PU_DIR/talk.txt"
[ -f "$PU_TALK" ] || PU_TALK="$PU_SELF/talk.txt"

# Status-bar animations, same data-not-code idea: "name|frame|frame|...".
# A file in the state dir overrides the shipped one.
PU_ANIM="$PU_DIR/anim.txt"
[ -f "$PU_ANIM" ] || PU_ANIM="$PU_SELF/anim.txt"

# Not /tmp: Windows (Git Bash) has no writable /tmp of its own.
PU_STATE="${TMPDIR:-/tmp}/cc-pushups"
PU_STATE="${PU_STATE%/}"

PU_AGENT_REPS=5        # flat bonus per subagent: its tokens land in its own transcript, not ours

# Strip anything that isn't uuid-ish so a session id can't escape $PU_STATE.
pu_sid() { local s="${1:-default}"; printf '%s' "${s//[^A-Za-z0-9-]/}"; }

# Every state file here is optional (first run has none). A bare $(cat missing)
# returns nonzero, which aborts any caller running under `set -e` — so all
# optional reads go through this.
pu_read() { cat "$1" 2>/dev/null || true; }

# Sets PU_TIER (slug), PU_NAME (display), PU_TOKS (output tokens per rep),
# PU_CAP (max reps per turn), PU_DAILY (max reps per day), PU_NEXT (tier above).
pu_tier() {
  PU_TIER=$(pu_read "$PU_DIR/tier")
  case "$PU_TIER" in
    fat|couch)   PU_TIER=fat;  PU_NAME="fat fuck"    PU_TOKS=4000 PU_CAP=15 PU_DAILY=30  PU_NEXT="claude cuck" ;;
    rat|gymrat)  PU_TIER=rat;  PU_NAME="gym rat"     PU_TOKS=1000 PU_CAP=60 PU_DAILY=150 PU_NEXT="roid monkey" ;;
    roid|psycho) PU_TIER=roid; PU_NAME="roid monkey" PU_TOKS=600  PU_CAP=99 PU_DAILY=250 PU_NEXT="" ;;
    *)           PU_TIER=cuck; PU_NAME="claude cuck" PU_TOKS=2000 PU_CAP=35 PU_DAILY=75  PU_NEXT="gym rat" ;;
  esac
  # You can never owe more than a day's worth. Past that a number stops being a
  # target and becomes wallpaper — 340 owed motivates nobody.
  PU_MAX=$PU_DAILY

  # Tone is a separate axis from tier: tier sets the pace, tone sets the mouth.
  # A talk.txt in the state dir still wins over both.
  PU_TONE=$(pu_read "$PU_DIR/tone"); PU_TONE=${PU_TONE:-normal}
  # Resolve every time, not once at source: a talk.txt dropped in after lib.sh
  # was sourced must still win.
  if [ -f "$PU_DIR/talk.txt" ]; then
    PU_TALK="$PU_DIR/talk.txt"
  else
    case "$PU_TONE" in
      toxic) PU_TALK="$PU_SELF/talk-toxic.txt" ;;
      *)     PU_TALK="$PU_SELF/talk.txt" ;;
    esac
    [ -f "$PU_TALK" ] || PU_TALK="$PU_SELF/talk.txt"
  fi
}

# How many to demand right now. The whole debt is daunting and gets ignored;
# a bite-sized number is something you might actually drop and do.
pu_challenge() {
  PU_CHALLENGE=$1
  [ "$PU_CHALLENGE" -gt 20 ] && PU_CHALLENGE=20
  return 0
}

# pu_turn_tokens <transcript> <byte-offset> [line-offset] -> output tokens generated this turn.
# Real transcripts log each assistant message ~3x, so dedupe by message id or
# you bill triple. Only what was appended since the turn started is read: tail -c seeks straight
# to the byte, where tail -n +N had to scan the file from the top to count lines.
# Starting one byte early and dropping the first line discards the old trailing newline, or a
# line that was half-written when the offset was taken. A line offset (state written by an older
# start.sh, for a turn already in flight) still works the slow way.
pu_turn_tokens() {
  [ -f "$1" ] || { echo 0; return 0; }
  command -v jq >/dev/null 2>&1 || { echo 0; return 0; }
  { if [ -n "$2" ] && [ "$2" -gt 0 ]; then tail -c "+$2" "$1" | sed 1d
    elif [ -n "$3" ]; then tail -n "+$(( $3 + 1 ))" "$1"
    else cat "$1"; fi; } 2>/dev/null | jq -s '
    [ .[] | select(.type == "assistant" and .message.id != null) ]
    | unique_by(.message.id)
    | map(.message.usage.output_tokens // 0)
    | add // 0' 2>/dev/null || echo 0
}

# pu_reps <sid> -> sets PU_REPS, PU_CAPPED, PU_TOKENS. Returns 1 if no turn in flight.
# Not echo-based on purpose: $(...) would eat the other two in a subshell.
# The statusline calls this ~3x/second, so the token count is cached against
# transcript size — a stat, not a reparse, when nothing has been appended.
pu_reps() {
  local d="$PU_STATE/$1" tx off line agents size cache
  [ -f "$d.start" ] || return 1
  tx=$(pu_read "$d.tx"); off=$(pu_read "$d.off"); line=$(pu_read "$d.line")
  size=0; [ -f "$tx" ] && size=$(wc -c < "$tx" 2>/dev/null | tr -d ' ')
  cache=$(pu_read "$d.cache")
  if [ -n "$cache" ] && [ "${cache%% *}" = "$size" ]; then
    PU_TOKENS=${cache##* }
  else
    PU_TOKENS=$(pu_turn_tokens "$tx" "$off" "$line")
    printf '%s %s' "$size" "$PU_TOKENS" > "$d.cache" 2>/dev/null
  fi
  agents=$(wc -l < "$d.agents" 2>/dev/null | tr -d ' ')
  PU_REPS=$(( PU_TOKENS / PU_TOKS + ${agents:-0} * PU_AGENT_REPS ))
  PU_CAPPED=0
  if [ "$PU_REPS" -gt "$PU_CAP" ]; then PU_REPS=$PU_CAP; PU_CAPPED=1; fi
  return 0
}

# Sets PU_DEBT: everything owed, all turns, all sessions. Floored at 0.
# Ledger is append-only ("<delta>\t<capped>\t<earn|done|skip>\t<date>") rather
# than a counter file: two sessions ending at once can't lose a tally.
pu_debt() {
  PU_DEBT=0
  [ -f "$PU_LEDGER" ] || return 0          # first run: no ledger is not an error
  PU_DEBT=$(awk -F'\t' '{s+=$1} END {print s+0}' "$PU_LEDGER" 2>/dev/null) || PU_DEBT=0
  [ -z "$PU_DEBT" ] && PU_DEBT=0
  [ "$PU_DEBT" -lt 0 ] && PU_DEBT=0
  return 0                                 # else the -lt test above becomes the exit status
}

# Sets PU_TODAY: reps earned today, for the daily cap. Per-turn caps never
# bounded a long day — this is what stops a 140-turn session owing 200 reps.
pu_today() {
  PU_TODAY=0
  [ -f "$PU_LEDGER" ] || return 0
  PU_TODAY=$(awk -F'\t' -v d="$(date +%F)" '$3=="earn" && $4==d {s+=$1} END {print s+0}' \
    "$PU_LEDGER" 2>/dev/null) || PU_TODAY=0
  [ -z "$PU_TODAY" ] && PU_TODAY=0
  return 0
}

# Debt above the ceiling lapses. Logged as `lapse` rather than silently dropped,
# so the ledger still shows exactly how much you let rot. Sets PU_LAPSED to the
# amount written off this call (0 if none). Call after pu_tier.
pu_settle() {
  PU_LAPSED=0
  pu_debt
  [ "$PU_DEBT" -le "${PU_MAX:-75}" ] && return 0
  PU_LAPSED=$(( PU_DEBT - PU_MAX ))
  pu_pay "-$PU_LAPSED" lapse
  PU_DEBT=$PU_MAX
  return 0
}

# Sets PU_LAPSED_TOTAL: everything ever allowed to rot.
pu_lapsed_total() {
  PU_LAPSED_TOTAL=0
  [ -f "$PU_LEDGER" ] || return 0
  PU_LAPSED_TOTAL=$(awk -F'\t' '$3=="lapse" {s-=$1} END {print s+0}' "$PU_LEDGER" 2>/dev/null) || PU_LAPSED_TOTAL=0
  [ -z "$PU_LAPSED_TOTAL" ] && PU_LAPSED_TOTAL=0
  return 0
}

# pu_pay <delta> <kind> — record a ledger line.
pu_pay() { mkdir -p "$PU_DIR"; printf '%s\t0\t%s\t%s\n' "$1" "$2" "$(date +%F)" >> "$PU_LEDGER"; }

# pu_pick <kind> <seed> -> one line for the current tier, chosen by seed.
pu_pick() {
  [ -f "$PU_TALK" ] || return 0
  awk -F'|' -v t="$PU_TIER" -v k="$1" -v s="$2" '
    /^[[:space:]]*(#|$)/ { next }
    ($1==t || $1=="*") && $2==k { a[++n]=$3 }
    END { if (n) print a[(s % n) + 1] }' "$PU_TALK"
}

# pu_anim [state] -> sets PU_FRAME to the current frame, "" if off/missing.
# Rows inside a frame are separated by "^". One frame per second: `date +%s` is
# the fastest clock portable bash has, and this only needs to look alive.
#
# NOTE the status line is event-driven and debounced at 300ms; without
# `"refreshInterval": 1` in settings.json it only advances when something else
# happens, so it freezes during a long tool call. install.sh sets it.
pu_anim() {
  local state=${1:-work} name
  PU_FRAME=""
  name=$(pu_read "$PU_DIR/anim"); name=${name:-flex}
  [ "$name" = none ] && return 0
  [ -f "$PU_ANIM" ] || return 0
  PU_FRAME=$(pu_anim_frame "$name" "$state")
  # a set need only define `work`; other states fall back to it
  [ -n "$PU_FRAME" ] || [ "$state" = work ] || PU_FRAME=$(pu_anim_frame "$name" work)
  return 0
}

pu_anim_frame() {
  awk -F'|' -v n="$1" -v s="$2" -v t="$(date +%s)" '
    /^[[:space:]]*(#|$)/ { next }
    $1 == n && $2 == s { f = NF - 2; if (f > 0) printf "%s", $(( t % f ) + 3); exit }
  ' "$PU_ANIM" 2>/dev/null
}

# pu_anim_names -> every animation set defined in the file, one per line.
pu_anim_names() {
  [ -f "$PU_ANIM" ] || return 0
  awk -F'|' '/^[[:space:]]*(#|$)/ { next } NF > 2 && !seen[$1]++ { print $1 }' "$PU_ANIM"
}

# pu_jab <debt> -> short jab for the status bar. Returns 1 if nothing owed.
# Seeded by debt, NOT $RANDOM: the statusline redraws ~3x/sec and a random
# pick would strobe. Same debt = same jab; it rotates as the number climbs.
pu_jab() {
  local d=$1 k t
  [ "$d" -le 0 ] && return 1
  if   [ "$d" -le 20 ];  then k=jab-low
  elif [ "$d" -le 50 ];  then k=jab-mid
  elif [ "$d" -le 100 ]; then k=jab-high
  else                        k=jab-max
  fi
  t=$(pu_pick "$k" "$d")
  [ -n "$t" ] || return 1
  printf '%s' "$t"
}

# pu_talk <reps> -> the turn-end line. {n} in the data file becomes the count.
# $RANDOM here is fine and wanted: this renders once per turn, so it can vary.
pu_talk() {
  local r=$1 k t
  if   [ "$r" -eq 0 ];  then k=tally-zero
  elif [ "$r" -le 10 ]; then k=tally-low
  elif [ "$r" -le 30 ]; then k=tally-mid
  else                       k=tally-high
  fi
  t=$(pu_pick "$k" "$RANDOM")
  t=${t:-"$r reps."}
  printf '%s' "${t//\{n\}/$r}"
}

# pu_notify <title> <body> — best effort desktop notification, never fails a hook.
# No Windows toast: the PowerShell incantations are fragile and untested here.
# The status bar is the reliable channel on every platform.
pu_notify() {
  local body=$2
  body=${body//\"/}; body=${body//\\/}   # user-authored talk.txt must not break osascript
  case "$(uname -s 2>/dev/null)" in
    Darwin) osascript -e "display notification \"$body\" with title \"$1\"" 2>/dev/null ;;
    Linux)  command -v notify-send >/dev/null 2>&1 && notify-send "$1" "$body" 2>/dev/null ;;
  esac
  return 0
}
