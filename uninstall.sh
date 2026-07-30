#!/usr/bin/env bash
# Removes the hooks, restores the statusline you had before. Keeps your ledger
# unless you pass --purge.
set -e
. "$(cd "$(dirname "$0")" && pwd)/lib.sh"
SETTINGS="${CLAUDE_SETTINGS:-$HOME/.claude/settings.json}"
[ -f "$SETTINGS" ] || { echo "no $SETTINGS"; exit 0; }

wrapped=$(cat "$PU_DIR/wrapped" 2>/dev/null || true)
tmp=$(mktemp)
jq --arg d "$PU_SELF" --arg w "$wrapped" '
  .hooks //= {}
  | .hooks |= with_entries(
      .value |= map(.hooks |= map(select(.command | contains($d) | not)))
             | map(select(.hooks | length > 0)) )
  | if $w == "" then del(.statusLine)
    else .statusLine = { type: "command", command: $w } end
  | if (.hooks | length) == 0 then del(.hooks) else . end
' "$SETTINGS" > "$tmp" && mv "$tmp" "$SETTINGS"

for d in /usr/local/bin "$HOME/.local/bin" "$HOME/bin"; do
  [ -L "$d/pu" ] && rm -f "$d/pu"
done
rm -f "$PU_STATE"/*.start "$PU_STATE"/*.agents 2>/dev/null || true

if [ "$1" = "--purge" ]; then
  rm -rf "$PU_DIR"; echo "purged $PU_DIR (ledger, tier, custom talk.txt)."
else
  echo "kept your ledger in $PU_DIR — rerun with --purge to delete it."
fi
echo "uninstalled. restart Claude Code."
