#!/usr/bin/env bash
# Hermes shell-hook bridge. Configure this script for pre_llm_call,
# post_api_request, on_session_end and subagent_stop.
set -e
PU_DEFAULT_HOME="${PU_DEFAULT_HOME:-$HOME/.hermes/pushups}"
export PU_DEFAULT_HOME
. "$(cd "$(dirname "$0")" && pwd)/lib.sh"

payload=$(cat)
event=$(printf '%s' "$payload" | jq -r '.hook_event_name // ""' 2>/dev/null)
sid=$(pu_sid "$(printf '%s' "$payload" | jq -r '.session_id // "default"' 2>/dev/null)")
[ -n "$sid" ] || sid=default
mkdir -p "$PU_STATE" "$PU_DIR"
d="$PU_STATE/$sid"

case "$event" in
  pre_llm_call)
    : > "$d.tokens"
    : > "$d.apis"
    : > "$d.agents"
    rm -f "$d.cache"
    date +%s > "$d.start"
    ;;
  post_api_request)
    api=$(printf '%s' "$payload" | jq -r '.extra.api_request_id // empty' 2>/dev/null)
    [ -n "$api" ] || api=$(printf '%s' "$payload" | jq -r '.extra.api_call_count // empty' 2>/dev/null)
    if [ -n "$api" ] && grep -qxF "$api" "$d.apis" 2>/dev/null; then
      :
    else
      [ -n "$api" ] && printf '%s\n' "$api" >> "$d.apis"
      tokens=$(printf '%s' "$payload" | jq -r '.extra.usage.output_tokens // .extra.response.usage.output_tokens // 0' 2>/dev/null)
      case "$tokens" in ''|*[!0-9]*) tokens=0 ;; esac
      printf '%s\n' "$tokens" >> "$d.tokens"
      rm -f "$d.cache"
    fi
    ;;
  subagent_stop)
    echo x >> "$d.agents"
    rm -f "$d.cache"
    ;;
  on_session_end)
    pu_tier
    pu_reps "$sid" || exit 0
    rm -f "$d.start" "$d.cache"

    pu_today
    left=$(( PU_DAILY - PU_TODAY ))
    [ "$left" -lt 0 ] && left=0
    maxed=0
    if [ "$PU_REPS" -gt "$left" ]; then PU_REPS=$left; maxed=1; fi

    if [ "$PU_REPS" -gt 0 ]; then
      printf '+%s\t%s\tearn\t%s\n' "$PU_REPS" "$PU_CAPPED" "$(date +%F)" >> "$PU_LEDGER"
    fi
    pu_debt

    msg=$(pu_talk "$PU_REPS")
    [ "$PU_DEBT" -ne "$PU_REPS" ] && msg="$msg ($PU_DEBT owed total)"
    if [ "$maxed" = 1 ]; then
      msg="$msg — daily cap of $PU_DAILY hit, you are off the hook until tomorrow."
    else
      capped3=$(grep 'earn	' "$PU_LEDGER" 2>/dev/null | tail -n 3 | cut -f2 | sort -u)
      if [ "$capped3" = "1" ] && [ "$(grep -c 'earn	' "$PU_LEDGER" 2>/dev/null)" -ge 3 ] \
         && [ -n "$PU_NEXT" ]; then
        msg="$msg — third cap in a row. move up to $PU_NEXT or admit it."
      fi
    fi

    pu_notify "pushups: $PU_NAME" "$msg"
    ;;
esac

# Shell hooks should not inject context or block anything.
printf '{}\n'
