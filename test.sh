#!/usr/bin/env bash
# ponytail: one check. `bash test.sh` — no framework, no fixtures.
# Hermetic: PU_HOME is a temp dir, so it never touches your real ledger or tier.
set -e
export PU_HOME=$(mktemp -d)
. "$(cd "$(dirname "$0")" && pwd)/lib.sh"
PU_STATE=$(mktemp -d); export PU_STATE; sid=test; d="$PU_STATE/$sid"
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

# --- Hermes hook accounting --------------------------------------------------
tier cuck
: > "$PU_LEDGER"
hermes_payload() { jq -nc "$1"; }
hermes_payload '{hook_event_name:"pre_llm_call", session_id:"hermes-test"}' | bash "$PU_SELF/hermes.sh" >/dev/null
hermes_payload '{hook_event_name:"post_api_request", session_id:"hermes-test", extra:{api_request_id:"a1", usage:{output_tokens:5000}}}' | bash "$PU_SELF/hermes.sh" >/dev/null
hermes_payload '{hook_event_name:"post_api_request", session_id:"hermes-test", extra:{api_request_id:"a1", usage:{output_tokens:5000}}}' | bash "$PU_SELF/hermes.sh" >/dev/null
hermes_payload '{hook_event_name:"subagent_stop", session_id:"hermes-test", extra:{child_status:"completed"}}' | bash "$PU_SELF/hermes.sh" >/dev/null
pu_reps hermes-test; eq "Hermes sums API output once plus subagent" "$PU_REPS/$PU_TOKENS" "7/5000"
hermes_payload '{hook_event_name:"on_session_end", session_id:"hermes-test", extra:{completed:true, interrupted:false}}' | bash "$PU_SELF/hermes.sh" >/dev/null
pu_debt; eq "Hermes banks reps on session end" "$PU_DEBT" 7

# --- debt --------------------------------------------------------------------
rm -f "$PU_LEDGER"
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

# A quote in user-authored talk.txt would break the osascript notification.
pu_notify "test" 'he said "no" \ and left' >/dev/null && echo "ok   notify survives quotes"

# --- misc --------------------------------------------------------------------
eq "sid cannot escape state dir" "$(pu_sid '../../etc/passwd')" "etcpasswd"
echo "all passed"
