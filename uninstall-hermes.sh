#!/usr/bin/env bash
# Remove the Hermes integration without deleting the ledger.
set -euo pipefail
case "${1:-}" in
  default) PROFILE_HOME="$HOME/.hermes" ;;
  '')     PROFILE_HOME=${HERMES_HOME:-"$HOME/.hermes"}; PROFILE_HOME=${PROFILE_HOME%/} ;;
  *[!A-Za-z0-9_-]*) echo "invalid Hermes profile name: $1" >&2; exit 2 ;;
  *)      PROFILE_HOME="$HOME/.hermes/profiles/$1" ;;
esac

HERMES_HOME="$PROFILE_HOME" hermes plugins disable claude_pushups 2>/dev/null || true
[ -L "$PROFILE_HOME/plugins/claude_pushups" ] && rm "$PROFILE_HOME/plugins/claude_pushups"
if [ -L "$HOME/.local/bin/hpu" ]; then
  target=$(readlink "$HOME/.local/bin/hpu")
  case "$target" in */claude-pushups/hpu) rm "$HOME/.local/bin/hpu" ;; esac
fi
echo "removed plugin link; ledger preserved at $PROFILE_HOME/pushups/ledger"
