"""Hermes CLI adapter for claude-pushups.

Counts output tokens from Hermes' per-request hooks, banks push-up debt once at
turn completion, and appends a compact tally to the final response. State is
profile-local under $HERMES_HOME/pushups.
"""

from __future__ import annotations

import os
import random
import shlex
import subprocess
import sys
import threading
from datetime import date
from pathlib import Path
from typing import Any

try:
    import fcntl
except ImportError:  # pragma: no cover - non-POSIX fallback
    fcntl = None  # type: ignore[assignment]


ROOT = Path(__file__).resolve().parent
_AGENT_REPS = 5
_TIERS = {
    "fat": ("fat fuck", 4000, 15, 30, "claude cuck"),
    "cuck": ("claude cuck", 2000, 35, 75, "gym rat"),
    "rat": ("gym rat", 1000, 60, 150, "roid monkey"),
    "roid": ("roid monkey", 600, 99, 250, ""),
}
_TIER_ALIASES = {"couch": "fat", "casual": "cuck", "gymrat": "rat", "psycho": "roid"}
_turns: dict[str, dict[str, Any]] = {}
_turn_lock = threading.RLock()


def _hermes_home() -> Path:
    return Path(
        os.environ.get("HERMES_HOME", str(Path.home() / ".hermes"))
    ).expanduser()


def _state_dir() -> Path:
    return _hermes_home() / "pushups"


def _ledger() -> Path:
    return _state_dir() / "ledger"


def _tier() -> tuple[str, str, int, int, int, str]:
    try:
        slug = (_state_dir() / "tier").read_text(encoding="utf-8").strip()
    except OSError:
        slug = "cuck"
    slug = _TIER_ALIASES.get(slug, slug)
    if slug not in _TIERS:
        slug = "cuck"
    name, tokens_per_rep, turn_cap, daily_cap, next_tier = _TIERS[slug]
    return slug, name, tokens_per_rep, turn_cap, daily_cap, next_tier


def _read_ledger_lines(handle=None) -> list[str]:
    if handle is not None:
        handle.seek(0)
        return handle.read().splitlines()
    try:
        return _ledger().read_text(encoding="utf-8").splitlines()
    except OSError:
        return []


def _sum_ledger(lines: list[str]) -> int:
    total = 0
    for line in lines:
        try:
            total += int(line.split("\t", 1)[0])
        except (ValueError, IndexError):
            continue
    return max(0, total)


def _debt() -> int:
    return _sum_ledger(_read_ledger_lines())


def _today(lines: list[str] | None = None) -> int:
    lines = _read_ledger_lines() if lines is None else lines
    today = date.today().isoformat()
    total = 0
    for line in lines:
        fields = line.split("\t")
        if len(fields) >= 4 and fields[2] == "earn" and fields[3] == today:
            try:
                total += int(fields[0])
            except ValueError:
                pass
    return max(0, total)


def _append_ledger(delta: int, capped: int, kind: str) -> None:
    _state_dir().mkdir(parents=True, exist_ok=True)
    with _ledger().open("a", encoding="utf-8") as handle:
        if fcntl is not None:
            fcntl.flock(handle.fileno(), fcntl.LOCK_EX)
        handle.write(f"{delta:+d}\t{capped}\t{kind}\t{date.today().isoformat()}\n")
        handle.flush()
        if fcntl is not None:
            fcntl.flock(handle.fileno(), fcntl.LOCK_UN)


def _bank_with_daily_cap(reps: int, capped: int, daily_cap: int) -> tuple[int, bool]:
    """Atomically trim to daily headroom and append the earn entry."""
    _state_dir().mkdir(parents=True, exist_ok=True)
    with _ledger().open("a+", encoding="utf-8") as handle:
        if fcntl is not None:
            fcntl.flock(handle.fileno(), fcntl.LOCK_EX)
        lines = _read_ledger_lines(handle)
        headroom = max(0, daily_cap - _today(lines))
        earned = min(reps, headroom)
        daily_maxed = reps > headroom
        if earned:
            handle.seek(0, os.SEEK_END)
            handle.write(f"+{earned}\t{capped}\tearn\t{date.today().isoformat()}\n")
            handle.flush()
        if fcntl is not None:
            fcntl.flock(handle.fileno(), fcntl.LOCK_UN)
    return earned, daily_maxed


def _settle() -> int:
    """Trim debt above the ceiling, logging the excess as a lapse.

    Mirrors pu_settle() in lib.sh: you can never owe more than a day's worth,
    because past that the number stops being a target and becomes wallpaper.
    The excess is written to the ledger as `lapse` rather than dropped, so the
    history still shows exactly how much was left to rot. Returns that amount.
    """
    ceiling = _tier()[4]  # daily cap doubles as the outstanding ceiling
    debt = _debt()
    if debt <= ceiling:
        return 0
    lapsed = debt - ceiling
    _append_ledger(-lapsed, 0, "lapse")
    return lapsed


def _talk_file() -> Path:
    custom = _state_dir() / "talk.txt"
    return custom if custom.is_file() else ROOT / "talk.txt"


def _talk_options(kind: str, slug: str) -> list[str]:
    try:
        lines = _talk_file().read_text(encoding="utf-8").splitlines()
    except OSError:
        return []
    options = []
    for line in lines:
        stripped = line.strip()
        if not stripped or stripped.startswith("#"):
            continue
        fields = line.split("|", 2)
        if len(fields) == 3 and fields[0] in {slug, "*"} and fields[1] == kind:
            options.append(fields[2])
    return options


def _jab(debt: int, slug: str) -> str:
    if debt <= 0:
        return ""
    kind = (
        "jab-low"
        if debt <= 20
        else "jab-mid"
        if debt <= 50
        else "jab-high"
        if debt <= 100
        else "jab-max"
    )
    options = _talk_options(kind, slug)
    return options[debt % len(options)] if options else "reps are waiting"


def _tally(reps: int, slug: str) -> str:
    kind = (
        "tally-zero"
        if reps == 0
        else "tally-low"
        if reps <= 10
        else "tally-mid"
        if reps <= 30
        else "tally-high"
    )
    options = _talk_options(kind, slug)
    text = random.choice(options) if options else f"{reps} reps."
    return text.replace("{n}", str(reps))


def _session_key(kwargs: dict[str, Any], parent: bool = False) -> str:
    key = kwargs.get("parent_session_id" if parent else "session_id") or "default"
    return str(key)


def _on_pre_llm_call(**kwargs: Any) -> None:
    key = _session_key(kwargs)
    with _turn_lock:
        _turns[key] = {
            "turn_id": str(kwargs.get("turn_id") or ""),
            "output_tokens": 0,
            "agents": 0,
        }


def _on_post_api_request(**kwargs: Any) -> None:
    key = _session_key(kwargs)
    usage = kwargs.get("usage") or {}
    if not isinstance(usage, dict):
        return
    raw = usage.get("output_tokens", usage.get("completion_tokens", 0))
    try:
        output_tokens = max(0, int(raw or 0))
    except (TypeError, ValueError):
        return
    with _turn_lock:
        state = _turns.get(key)
        if state is None:
            return
        state["output_tokens"] += output_tokens
        if kwargs.get("turn_id"):
            state["turn_id"] = str(kwargs["turn_id"])


def _on_subagent_stop(**kwargs: Any) -> None:
    key = _session_key(kwargs, parent=True)
    with _turn_lock:
        state = _turns.get(key)
        if state is not None:
            state["agents"] += 1


def _publish_tui_status(session_id: str, text: str, debt: int) -> bool:
    """Use the TUI's existing notice event spine as a private status slot.

    Hermes has no public plugin status-segment API. The TUI gateway does have a
    stable internal ``notification.show`` event rendered in the status bar, so
    use it when that module is already loaded. Never import the gateway here:
    that would start TUI machinery in classic CLI/gateway processes.

    Credits notices are safety/billing information and own the same slot. If
    one is active, leave it alone and fall back to the transcript tally.
    """
    server = sys.modules.get("tui_gateway.server")
    emit = getattr(server, "_emit", None) if server is not None else None
    if not callable(emit):
        return False

    try:
        sessions = getattr(server, "_sessions", {})
        wire_sid = session_id
        session = sessions.get(session_id) or {}
        if not session:
            for candidate_sid, candidate in sessions.items():
                candidate_agent = candidate.get("agent")
                if str(getattr(candidate_agent, "session_id", "")) == session_id:
                    wire_sid = str(candidate_sid)
                    session = candidate
                    break
        agent = session.get("agent")
        latch = getattr(agent, "_credits_latch", None) or {}
        if latch.get("active"):
            return False
        emit(
            "notification.show",
            wire_sid,
            {
                "text": text,
                "level": "warn" if debt else "success",
                "kind": "sticky",
                "key": "pushups.debt",
                "id": "pushups.debt",
            },
        )
        return True
    except Exception:
        return False


def _on_transform_llm_output(**kwargs: Any) -> str | None:
    response = kwargs.get("response_text")
    if not isinstance(response, str) or not response:
        return None
    key = _session_key(kwargs)
    with _turn_lock:
        state = _turns.pop(key, None)
    if state is None:
        return None

    slug, _name, tokens_per_rep, turn_cap, daily_cap, _next = _tier()
    uncapped = state["output_tokens"] // tokens_per_rep + state["agents"] * _AGENT_REPS
    reps = min(uncapped, turn_cap)
    capped = int(uncapped > turn_cap)
    earned, daily_maxed = _bank_with_daily_cap(reps, capped, daily_cap)
    lapsed = _settle()
    debt = _debt()

    line = f"💪 {earned} reps this turn"
    if lapsed:
        line += f" · {lapsed} lapsed"
    if debt:
        line += f" · {debt} owed"
        jab = _jab(debt, slug)
        if jab:
            line += f" — {jab}"
    elif earned == 0:
        line += f" — {_tally(0, slug)}"
    if daily_maxed:
        line += f" · daily cap {daily_cap} hit"

    status = f"💪 {debt} owed"
    jab = _jab(debt, slug)
    if jab:
        status += f" — {jab}"
    if _publish_tui_status(key, status, debt):
        return response.rstrip()
    return f"{response.rstrip()}\n\n{line}"


def _handle_slash(raw_args: str) -> str:
    try:
        args = shlex.split(raw_args or "")
    except ValueError as exc:
        return f"Invalid /pu arguments: {exc}"
    env = os.environ.copy()
    env["PU_HOME"] = str(_state_dir())
    command = [str(ROOT / "pu"), *args]
    try:
        result = subprocess.run(
            command, env=env, text=True, capture_output=True, timeout=10, check=False
        )
    except (OSError, subprocess.SubprocessError) as exc:
        return f"pushups command failed: {exc}"
    output = (result.stdout or result.stderr).strip()
    return output or f"pushups command exited {result.returncode}"


def register(ctx) -> None:
    ctx.register_hook("pre_llm_call", _on_pre_llm_call)
    ctx.register_hook("post_api_request", _on_post_api_request)
    ctx.register_hook("transform_llm_output", _on_transform_llm_output)
    ctx.register_hook("subagent_stop", _on_subagent_stop)
    for command in ("pu", "pushups"):
        ctx.register_command(
            command,
            handler=_handle_slash,
            description="Show or pay output-token push-up debt.",
            args_hint="[done|skip|N|tier NAME]",
        )
