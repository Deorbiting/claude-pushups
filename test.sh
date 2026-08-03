#!/usr/bin/env bash
# ponytail: one check. `bash test.sh` — no framework, no fixtures.
# Hermetic: PU_HOME is a temp dir, so it never touches your real ledger or tier.
set -e
export PU_HOME=$(mktemp -d)
. "$(cd "$(dirname "$0")" && pwd)/lib.sh"
PU_STATE=$(mktemp -d); sid=test; d="$PU_STATE/$sid"
trap 'rm -rf "$PU_HOME" "$PU_STATE"' EXIT

eq() { [ "$2" = "$3" ] && echo "ok   $1" || { echo "FAIL $1: want $3, got $2"; exit 1; }; }
tier() { echo "$1" > "$PU_DIR/tier"; pu_tier; }

# A transcript that logs each message 3x, exactly like the real ones do.
mktx() {
  : > "$d.tx.jsonl"
  for id in $(seq 1 ${1:-1}); do
    for _ in 1 2 3; do
      printf '{"type":"assistant","message":{"id":"m%s","usage":{"output_tokens":%s}}}\n' \
        "$id" "${2:-1000}" >> "$d.tx.jsonl"
    done
  done
  printf '%s' "$d.tx.jsonl" > "$d.tx"; printf '0' > "$d.line"
  : > "$d.agents"; date +%s > "$d.start"; rm -f "$d.cache"
}
agents() { local i=0; : > "$d.agents"
           while [ "$i" -lt "$1" ]; do echo x >> "$d.agents"; i=$(( i + 1 )); done
           rm -f "$d.cache"; }

# --- tiers -------------------------------------------------------------------
tier cuck; eq "default tier"   "$PU_TOKS/$PU_CAP/$PU_DAILY" "2000/35/75"
tier roid; eq "top tier"       "$PU_TOKS/$PU_DAILY" "600/250"
eq "top tier has no next"      "$PU_NEXT" ""
tier bogus; eq "unknown falls back to cuck" "$PU_TIER/$PU_TOKS" "cuck/2000"
for pair in couch:fat casual:cuck psycho:roid; do
  tier "${pair%%:*}"; eq "alias ${pair%%:*} -> ${pair##*:}" "$PU_TIER" "${pair##*:}"
done

# --- token accounting --------------------------------------------------------
tier cuck
mktx 3 1000; pu_reps $sid
eq "dedupes triple-logged messages" "$PU_TOKENS" 3000   # 9 lines, 3 ids, 1000 each
eq "3000 tokens at 2000/rep = 1"    "$PU_REPS" 1
mktx 30 1000; pu_reps $sid; eq "30k tokens = 15 reps"  "$PU_REPS" 15
mktx 1 500;   pu_reps $sid; eq "sub-rep turn is free"  "$PU_REPS" 0
mktx 3 1000; agents 2; pu_reps $sid; eq "agents add 5 each" "$PU_REPS" 11
mktx 200 1000; pu_reps $sid
eq "huge turn clamps to per-turn cap" "$PU_REPS" 35
eq "clamp sets the flag"              "$PU_CAPPED" 1
mktx 3 1000; pu_reps $sid; eq "flag resets" "$PU_CAPPED" 0
rm -f "$d.start"; pu_reps $sid && { echo "FAIL no in-flight turn should return 1"; exit 1; }
echo "ok   no turn in flight = no count"

# Cache must not go stale when the transcript grows mid-turn.
mktx 3 1000; pu_reps $sid; eq "cache warm"  "$PU_REPS" 1
for _ in 1 2 3; do printf '{"type":"assistant","message":{"id":"mX","usage":{"output_tokens":9000}}}\n' >> "$d.tx.jsonl"; done
pu_reps $sid; eq "cache invalidates on growth" "$PU_REPS" 6

# --- debt --------------------------------------------------------------------
pu_debt; eq "no ledger = no debt" "$PU_DEBT" 0
printf '+21\t0\tearn\t2020-01-01\n+14\t1\tearn\t2020-01-01\n' > "$PU_LEDGER"
pu_debt; eq "debt sums earns"     "$PU_DEBT" 35
pu_pay -10 done; pu_debt; eq "partial payment"     "$PU_DEBT" 25
pu_pay -999 done; pu_debt; eq "overpay floors at 0" "$PU_DEBT" 0

# --- daily cap ---------------------------------------------------------------
today=$(date +%F)
printf '+21\t0\tearn\t2020-01-01\n' > "$PU_LEDGER"
pu_today; eq "old days do not count toward today" "$PU_TODAY" 0
printf '+30\t0\tearn\t%s\n+20\t0\tearn\t%s\n' "$today" "$today" >> "$PU_LEDGER"
pu_today; eq "today sums today only" "$PU_TODAY" 50
printf -- '-10\t0\tdone\t%s\n' "$today" >> "$PU_LEDGER"
pu_today; eq "paying reps off does not buy daily headroom" "$PU_TODAY" 50

# --- debt ceiling ------------------------------------------------------------
# Unbounded debt stops being a target and becomes wallpaper, so anything over a
# day's worth rots — logged as `lapse`, never silently dropped.
tier cuck   # ceiling 75
printf '+300\t0\tearn\t2020-01-01\n' > "$PU_LEDGER"
pu_settle
eq "debt over the ceiling is trimmed"  "$PU_DEBT" 75
eq "the excess is reported"            "$PU_LAPSED" 225
eq "and written to the ledger"         "$(grep -c 'lapse' "$PU_LEDGER")" 1
pu_lapsed_total; eq "lapsed total"     "$PU_LAPSED_TOTAL" 225

pu_settle
eq "settling again is a no-op"         "$PU_LAPSED" 0
pu_debt; eq "debt stays at the ceiling" "$PU_DEBT" 75

printf '+10\t0\tearn\t2020-01-01\n' > "$PU_LEDGER"
pu_settle
eq "debt under the ceiling is untouched" "$PU_DEBT" 10
eq "nothing lapses"                      "$PU_LAPSED" 0

tier fat    # ceiling 30, so the same debt lapses harder
printf '+300\t0\tearn\t2020-01-01\n' > "$PU_LEDGER"
pu_settle; eq "ceiling follows the tier" "$PU_DEBT" 30
rm -f "$PU_LEDGER"

# --- talk.txt ----------------------------------------------------------------
tier cuck
eq "jab is stable for a given debt" "$(pu_jab 47)" "$(pu_jab 47)"
[ "$(pu_jab 7)" != "$(pu_jab 77)" ] && echo "ok   jab escalates with debt"
pu_jab 0 && { echo "FAIL jab should be silent at zero"; exit 1; }
echo "ok   jab silent at zero"
eq "{n} is substituted" "$(pu_talk 9 | grep -c 9)" "1"

tier fat;  a=$(pu_jab 5)
tier roid; b=$(pu_jab 5)
[ "$a" != "$b" ] && echo "ok   tiers get different abuse" \
                 || { echo "FAIL fat and roid gave the same jab: $a"; exit 1; }

for t in fat cuck rat roid; do
  tier "$t"
  for k in jab-low jab-mid jab-high jab-max tally-zero tally-low tally-mid tally-high; do
    [ -n "$(pu_pick "$k" 0)" ] || { echo "FAIL $t/$k is empty"; exit 1; }
  done
done
echo "ok   all 4 tiers x 8 brackets resolve"

# Jabs share the statusline with the context bar, cost and timer: keep them short.
long=$(awk -F'|' '/^[[:space:]]*(#|$)/{next} $2 ~ /^jab-/ && length($3) > 28 {print $1"/"$3}' "$PU_TALK")
[ -z "$long" ] || { echo "FAIL jab too long for the status bar:"; echo "$long"; exit 1; }
echo "ok   every jab fits the status bar"

# Exercise notification quoting without touching the desktop notification daemon.
uname() { printf 'Linux\n'; }
notify-send() { printf '%s\n' "$@" > "$PU_HOME/notify.args"; }
pu_notify "test" 'he said "no" \ and left'
eq "notify title" "$(sed -n '1p' "$PU_HOME/notify.args")" "test"
eq "notify survives quotes" "$(sed -n '2p' "$PU_HOME/notify.args")" "he said no  and left"

# --- tone ---------------------------------------------------------------------
# Toxic mode must be complete on its own, or a bracket renders blank in the wild.
echo toxic > "$PU_DIR/tone"; tier cuck
eq "toxic mode selects its own file" "$(basename "$PU_TALK")" "talk-toxic.txt"
for t in fat cuck rat roid; do
  tier "$t"
  for k in jab-low jab-mid jab-high jab-max tally-zero tally-low tally-mid tally-high; do
    [ -n "$(pu_pick "$k" 0)" ] || { echo "FAIL toxic $t/$k is empty"; exit 1; }
  done
done
echo "ok   toxic covers all 4 tiers x 8 brackets"
long=$(awk -F'|' '/^[[:space:]]*(#|$)/{next} $2 ~ /^jab-/ && length($3) > 28 {print $1"/"$3}' "$PU_SELF/talk-toxic.txt")
[ -z "$long" ] || { echo "FAIL toxic jab too long:"; echo "$long"; exit 1; }
echo "ok   every toxic jab fits the status bar"
tier cuck; norm=$(echo normal > "$PU_DIR/tone"; pu_tier; pu_jab 40)
tox=$(echo toxic > "$PU_DIR/tone"; pu_tier; pu_jab 40)
[ "$norm" != "$tox" ] && echo "ok   toxic actually differs from normal" \
  || { echo "FAIL toxic and normal gave the same jab"; exit 1; }
# A user talk.txt still wins over the tone.
printf 'cuck|jab-mid|mine\n' > "$PU_DIR/talk.txt"; echo toxic > "$PU_DIR/tone"; pu_tier
eq "user talk.txt beats the tone" "$(basename "$PU_TALK")" "talk.txt"
rm -f "$PU_DIR/talk.txt" "$PU_DIR/tone"; tier cuck

# --- challenge ----------------------------------------------------------------
# The whole debt is daunting and gets ignored; ask for something doable.
pu_challenge 8;   eq "small debt asks for all of it" "$PU_CHALLENGE" 8
pu_challenge 75;  eq "big debt is chunked"           "$PU_CHALLENGE" 20
pu_challenge 20;  eq "at the boundary"               "$PU_CHALLENGE" 20

# --- anim.txt ----------------------------------------------------------------
# Frames must be equal CHARACTER width or the status line jitters sideways.
# awk's length() counts bytes on macOS, so these glyphs need `wc -m`.
UTF=en_US.UTF-8; locale -a 2>/dev/null | grep -qix 'en_us.utf-8' || UTF=C.UTF-8
cw() { printf '%s' "$1" | LC_ALL=$UTF wc -m | tr -d ' '; }

rows() { printf '%s' "$1" | awk -F'^' '{print NF}'; }
row_n() { printf '%s' "$1" | awk -F'^' -v i="$2" '{printf "%s", $i}'; }

bad=""
while IFS= read -r line; do
  case "$line" in ''|'#'*) continue ;; esac
  case "$line" in *'|'*'|'*) : ;; *) continue ;; esac
  set_name=${line%%|*}; rest=${line#*|}
  state=${rest%%|*}; rest=${rest#*|}
  nrows=""; widths=""
  while :; do
    frame=${rest%%|*}
    r=$(rows "$frame")
    if [ -z "$nrows" ]; then
      nrows=$r
      i=1; while [ "$i" -le "$r" ]; do widths="$widths $(cw "$(row_n "$frame" "$i")")"; i=$((i+1)); done
    else
      [ "$r" = "$nrows" ] || bad="$bad $set_name/$state: frame has $r rows, expected $nrows;"
      i=1; for want in $widths; do
        got=$(cw "$(row_n "$frame" "$i")")
        [ "$got" = "$want" ] || bad="$bad $set_name/$state row$i=$got want $want;"
        i=$((i+1))
      done
    fi
    case "$rest" in *'|'*) rest=${rest#*|} ;; *) break ;; esac
  done
done < "$PU_ANIM"
[ -z "$bad" ] || { echo "FAIL animation frames inconsistent:$bad"; exit 1; }
echo "ok   frames agree on row count and per-row width"

for a in $(pu_anim_names); do
  echo "$a" > "$PU_DIR/anim"
  for st in work capped owed idle; do
    pu_anim "$st"
    [ -n "$PU_FRAME" ] || { echo "FAIL '$a' state '$st' produced no frame"; exit 1; }
  done
done
echo "ok   every set resolves in all 4 states"

# A set defining only `work` must fall back for the other states.
printf 'solo|work|AB|CD\n' > "$PU_DIR/anim.txt"
PU_ANIM="$PU_DIR/anim.txt"; echo solo > "$PU_DIR/anim"
pu_anim owed; [ -n "$PU_FRAME" ] && echo "ok   missing state falls back to work" \
  || { echo "FAIL no fallback for missing state"; exit 1; }
rm -f "$PU_DIR/anim.txt"; PU_ANIM="$PU_SELF/anim.txt"

echo none > "$PU_DIR/anim"; pu_anim
eq "none turns the animation off" "$PU_FRAME" ""
rm -f "$PU_DIR/anim"; pu_anim
[ -n "$PU_FRAME" ] && echo "ok   defaults to flex when unset"
echo bogus > "$PU_DIR/anim"; pu_anim
eq "unknown animation is silent, not broken" "$PU_FRAME" ""
rm -f "$PU_DIR/anim"

# Multi-row sets must actually carry a row separator through.
echo pressup > "$PU_DIR/anim"; pu_anim work
case "$PU_FRAME" in *'^'*) echo "ok   multi-row frame keeps its row separator" ;;
  *) echo "FAIL pressup lost its row separator: [$PU_FRAME]"; exit 1 ;; esac
rm -f "$PU_DIR/anim"

# The clock has to actually move it.
cyc() { awk -F'|' -v n=gains -v t="$1" '$1==n && $2=="work" { f=NF-2; printf "%s", $(( t % f ) + 3) }' "$PU_ANIM"; }
[ "$(cyc 0)" != "$(cyc 1)" ] && echo "ok   frames advance with the clock" \
  || { echo "FAIL frames do not cycle"; exit 1; }

# --- exit status -------------------------------------------------------------
# Claude Code DISCARDS the output of a status line that exits non-zero, which
# blanks the entire bar. A trailing `[ -n "$x" ] && printf ...` returns 1 when
# x is empty, so the script's exit status silently becomes the test's. This
# shipped once and emptied the status bar in every session.
run_rc() { "$@" >/dev/null 2>&1 && printf 0 || printf $?; }
for a in flex spin none bogus; do
  echo "$a" > "$PU_DIR/anim"
  eq "segment.sh exits 0 (anim=$a)" "$(run_rc bash "$PU_SELF/segment.sh" nosession)" 0
done
rm -f "$PU_DIR/anim"

sl_rc() {
  printf '%s' '{"session_id":"nosession"}' \
    | bash "$PU_SELF/statusline.sh" >/dev/null 2>&1 && printf 0 || printf $?
}
eq "statusline.sh exits 0 with no debt" "$(sl_rc)" 0
printf '+41\t0\tearn\t%s\n' "$(date +%F)" > "$PU_LEDGER"
eq "statusline.sh exits 0 with debt"    "$(sl_rc)" 0
echo pressup > "$PU_DIR/anim"
eq "statusline.sh exits 0 multi-row"    "$(sl_rc)" 0
rm -f "$PU_DIR/anim" "$PU_LEDGER"

# --- misc --------------------------------------------------------------------
eq "sid cannot escape state dir" "$(pu_sid '../../etc/passwd')" "etcpasswd"
echo "all passed"
