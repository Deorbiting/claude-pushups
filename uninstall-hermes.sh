#!/usr/bin/env bash
# Removes the Hermes shell hooks. Keeps your Hermes pushups ledger unless --purge.
set -euo pipefail

self_dir="$(cd "$(dirname "$0")" && pwd)"
for dep in python3 hermes; do
  command -v "$dep" >/dev/null 2>&1 || { echo "need $dep on PATH. install it and rerun."; exit 1; }
done

cfg="${HERMES_CONFIG:-$(hermes config path 2>/dev/null)}"
[ -n "$cfg" ] || cfg="${HERMES_HOME:-$HOME/.hermes}/config.yaml"
[ -f "$cfg" ] || { echo "no $cfg"; exit 0; }
cp "$cfg" "$cfg.pushups-backup"

python3 - "$cfg" "$self_dir/hermes.sh" <<'PY'
import sys
from pathlib import Path
try:
    import yaml
except Exception as exc:
    print(f"need PyYAML importable by python3: {exc}", file=sys.stderr)
    raise SystemExit(1)

cfg_path = Path(sys.argv[1])
command = str(Path(sys.argv[2]))
data = yaml.safe_load(cfg_path.read_text()) or {}
if not isinstance(data, dict):
    raise SystemExit(0)
hooks = data.get("hooks")
if isinstance(hooks, dict):
    for event in list(hooks):
        entries = hooks.get(event)
        if isinstance(entries, list):
            hooks[event] = [e for e in entries if not (isinstance(e, dict) and e.get("command") == command)]
            if not hooks[event]:
                del hooks[event]
    if not hooks:
        data.pop("hooks", None)
cfg_path.write_text(yaml.safe_dump(data, sort_keys=False))
PY

for d in /usr/local/bin "$HOME/.local/bin" "$HOME/bin"; do
  [ -L "$d/hpu" ] && rm -f "$d/hpu"
done
rm -f "${TMPDIR:-/tmp}/cc-pushups"/*.start "${TMPDIR:-/tmp}/cc-pushups"/*.agents \
      "${TMPDIR:-/tmp}/cc-pushups"/*.tokens "${TMPDIR:-/tmp}/cc-pushups"/*.apis 2>/dev/null || true

if [ "${1:-}" = "--purge" ]; then
  rm -rf "$HOME/.hermes/pushups"
  echo "purged $HOME/.hermes/pushups (ledger, tier, custom talk.txt)."
else
  echo "kept your ledger in $HOME/.hermes/pushups — rerun with --purge to delete it."
fi
echo "uninstalled Hermes hooks. restart Hermes."
