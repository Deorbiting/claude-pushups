#!/usr/bin/env bash
# Install into exactly one Hermes profile. Defaults to the active/default profile.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")" && pwd)

case "${1:-}" in
  default) PROFILE_HOME="$HOME/.hermes" ;;
  '')     PROFILE_HOME=${HERMES_HOME:-"$HOME/.hermes"}; PROFILE_HOME=${PROFILE_HOME%/} ;;
  *[!A-Za-z0-9_-]*) echo "invalid Hermes profile name: $1" >&2; exit 2 ;;
  *)      PROFILE_HOME="$HOME/.hermes/profiles/$1" ;;
esac

mkdir -p "$PROFILE_HOME/plugins" "$PROFILE_HOME/pushups" "$HOME/.local/bin"
PLUGIN_LINK="$PROFILE_HOME/plugins/claude_pushups"
if [ -e "$PLUGIN_LINK" ] && [ ! -L "$PLUGIN_LINK" ]; then
  echo "refusing to replace non-symlink: $PLUGIN_LINK" >&2
  exit 1
fi
ln -sfn "$ROOT" "$PLUGIN_LINK"
ln -sfn "$ROOT/hpu" "$HOME/.local/bin/hpu"
[ -f "$PROFILE_HOME/pushups/tier" ] || printf 'cuck\n' > "$PROFILE_HOME/pushups/tier"
chmod +x "$ROOT"/hpu "$ROOT"/pu "$ROOT"/*.sh

HERMES_HOME="$PROFILE_HOME" hermes plugins enable claude_pushups

echo "installed claude_pushups in $PROFILE_HOME only"
echo "restart Hermes, then use /pu or /pushups; shell status: hpu"
