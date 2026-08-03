#!/usr/bin/env bash
# Wires the hooks and statusline into ~/.claude/settings.json. Idempotent.
# Your existing statusline is preserved and wrapped, not replaced.
set -e
. "$(cd "$(dirname "$0")" && pwd)/lib.sh"

SETTINGS="${CLAUDE_SETTINGS:-$HOME/.claude/settings.json}"

for dep in jq awk; do
  command -v "$dep" >/dev/null 2>&1 || { echo "need $dep on PATH. install it and rerun."; exit 1; }
done

mkdir -p "$PU_DIR" "$(dirname "$SETTINGS")"
[ -f "$SETTINGS" ] || echo '{}' > "$SETTINGS"
jq -e . "$SETTINGS" >/dev/null 2>&1 || { echo "$SETTINGS is not valid JSON. fix it first."; exit 1; }
cp "$SETTINGS" "$SETTINGS.pushups-backup"

# Remember the statusline we're wrapping — unless it's already ours (re-install).
existing=$(jq -r '.statusLine.command // ""' "$SETTINGS")
case "$existing" in
  *claude-pushups/statusline.sh*|*"$PU_SELF/statusline.sh"*) : ;;
  '') : > "$PU_DIR/wrapped" ;;
  *) printf '%s\n' "$existing" > "$PU_DIR/wrapped"
     echo "wrapping your existing statusline: $existing" ;;
esac

chmod +x "$PU_SELF"/*.sh "$PU_SELF/pu"

# Add hooks only if absent, so re-running never duplicates them.
jq --arg d "$PU_SELF" '
  def ensure($event; $script):
    ($d + "/" + $script) as $cmd
    | if [ .hooks[$event][]?.hooks[]?.command ] | any(. == "bash " + $cmd)
      then .
      else .hooks[$event] += [ { hooks: [ { type: "command", command: ("bash " + $cmd) } ] } ]
      end;
  .hooks //= {}
  | ensure("UserPromptSubmit"; "start.sh")
  | ensure("SubagentStop";     "agent.sh")
  | ensure("Stop";             "stop.sh")
  # refreshInterval is required: the status line is event-driven, so without a
  # timer the animation and the live counter freeze during a long tool call.
  | .statusLine = { type: "command", command: ("bash " + $d + "/statusline.sh"), refreshInterval: 1 }
' "$SETTINGS.pushups-backup" > "$SETTINGS"

[ -f "$PU_DIR/tier" ] || echo cuck > "$PU_DIR/tier"

# `pu` on PATH is a convenience, not a requirement — never sudo for it.
for d in /usr/local/bin "$HOME/.local/bin" "$HOME/bin"; do
  case ":$PATH:" in *":$d:"*)
    if [ -w "$d" ]; then ln -sf "$PU_SELF/pu" "$d/pu"; echo "installed: $d/pu"; break; fi ;;
  esac
done
command -v pu >/dev/null 2>&1 || echo "note: 'pu' is not on PATH — call $PU_SELF/pu directly."

echo
echo "done. settings backed up to $SETTINGS.pushups-backup"
echo "hooks are read at startup, so restart Claude Code (or open a new session)."
echo
bash "$PU_SELF/pu" tier
