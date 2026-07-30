#!/usr/bin/env bash
# Wires claude-pushups into Hermes shell hooks. Idempotent.
set -euo pipefail

self_dir="$(cd "$(dirname "$0")" && pwd)"
for dep in jq python3 hermes; do
  command -v "$dep" >/dev/null 2>&1 || { echo "need $dep on PATH. install it and rerun."; exit 1; }
done

cfg="${HERMES_CONFIG:-$(hermes config path 2>/dev/null)}"
[ -n "$cfg" ] || cfg="${HERMES_HOME:-$HOME/.hermes}/config.yaml"
mkdir -p "$(dirname "$cfg")" "$HOME/.hermes/pushups"
[ -f "$cfg" ] || printf '{}\n' > "$cfg"
cp "$cfg" "$cfg.pushups-backup"

chmod +x "$self_dir"/*.sh "$self_dir/pu"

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
try:
    data = yaml.safe_load(cfg_path.read_text()) or {}
except Exception as exc:
    print(f"{cfg_path} is not valid YAML: {exc}", file=sys.stderr)
    raise SystemExit(1)
if not isinstance(data, dict):
    data = {}

hooks = data.setdefault("hooks", {})
if not isinstance(hooks, dict):
    hooks = data["hooks"] = {}

for event in ("pre_llm_call", "post_api_request", "on_session_end", "subagent_stop"):
    entries = hooks.setdefault(event, [])
    if not isinstance(entries, list):
        entries = hooks[event] = []
    if not any(isinstance(e, dict) and e.get("command") == command for e in entries):
        entries.append({"command": command, "timeout": 5})

cfg_path.write_text(yaml.safe_dump(data, sort_keys=False))
PY

# `hpu` uses ~/.hermes/pushups, avoiding collision with Claude Code's `pu`.
for d in /usr/local/bin "$HOME/.local/bin" "$HOME/bin"; do
  case ":$PATH:" in *":$d:"*)
    if [ -w "$d" ]; then ln -sf "$self_dir/pu" "$d/hpu"; echo "installed: $d/hpu"; break; fi ;;
  esac
done
command -v hpu >/dev/null 2>&1 || echo "note: 'hpu' is not on PATH — call $self_dir/pu via PU_DEFAULT_HOME=$HOME/.hermes/pushups."

echo
echo "done. Hermes config backed up to $cfg.pushups-backup"
echo "Run 'hermes hooks list' to review. New Hermes sessions must approve the hook, or start with --accept-hooks."
echo
PU_DEFAULT_HOME="$HOME/.hermes/pushups" "$self_dir/pu" tier
