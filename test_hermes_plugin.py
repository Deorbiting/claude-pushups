from __future__ import annotations

import importlib.util
import sys
import types
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent


def load_plugin():
    spec = importlib.util.spec_from_file_location(
        "claude_pushups_test", ROOT / "__init__.py"
    )
    module = importlib.util.module_from_spec(spec)
    assert spec.loader is not None
    spec.loader.exec_module(module)
    return module


@pytest.fixture()
def plugin(tmp_path, monkeypatch):
    monkeypatch.setenv("HERMES_HOME", str(tmp_path / ".hermes"))
    mod = load_plugin()
    mod._turns.clear()
    return mod


def test_banks_output_tokens_and_appends_tally(plugin):
    plugin._on_pre_llm_call(session_id="s1", turn_id="t1")
    plugin._on_post_api_request(
        session_id="s1", turn_id="t1", usage={"output_tokens": 4500}
    )
    result = plugin._on_transform_llm_output(response_text="done", session_id="s1")
    assert result.startswith("done\n\n💪 2 reps this turn")
    assert "2 owed" in result
    assert plugin._debt() == 2
    assert (
        plugin._on_transform_llm_output(response_text="done", session_id="s1") is None
    )


def test_tui_private_event_puts_debt_in_statusbar(plugin, monkeypatch):
    events = []
    server = types.SimpleNamespace(
        _emit=lambda *args: events.append(args),
        _sessions={
            "wire-s1": {
                "agent": types.SimpleNamespace(
                    session_id="s1", _credits_latch={"active": set()}
                )
            }
        },
    )
    monkeypatch.setitem(sys.modules, "tui_gateway.server", server)
    plugin._on_pre_llm_call(session_id="s1", turn_id="t1")
    plugin._on_post_api_request(
        session_id="s1", turn_id="t1", usage={"output_tokens": 4500}
    )
    result = plugin._on_transform_llm_output(response_text="done", session_id="s1")
    assert result == "done"
    assert events[0][0:2] == ("notification.show", "wire-s1")
    assert events[0][2]["text"].startswith("💪 2 owed")
    assert events[0][2]["key"] == "pushups.debt"


def test_tui_credits_notice_wins_statusbar(plugin, monkeypatch):
    events = []
    server = types.SimpleNamespace(
        _emit=lambda *args: events.append(args),
        _sessions={
            "s1": {
                "agent": types.SimpleNamespace(
                    _credits_latch={"active": {"credits.depleted"}}
                )
            }
        },
    )
    monkeypatch.setitem(sys.modules, "tui_gateway.server", server)
    plugin._on_pre_llm_call(session_id="s1", turn_id="t1")
    result = plugin._on_transform_llm_output(response_text="done", session_id="s1")
    assert result.startswith("done\n\n💪 0 reps this turn")
    assert events == []


def test_per_turn_and_daily_caps(plugin):
    plugin._state_dir().mkdir(parents=True)
    (plugin._state_dir() / "tier").write_text("fat\n")
    plugin._on_pre_llm_call(session_id="s1", turn_id="t1")
    plugin._on_post_api_request(
        session_id="s1", turn_id="t1", usage={"output_tokens": 999999}
    )
    plugin._on_transform_llm_output(response_text="done", session_id="s1")
    assert plugin._debt() == 15

    plugin._on_pre_llm_call(session_id="s1", turn_id="t2")
    plugin._on_post_api_request(
        session_id="s1", turn_id="t2", usage={"output_tokens": 999999}
    )
    plugin._on_transform_llm_output(response_text="done", session_id="s1")
    assert plugin._debt() == 30

    plugin._on_pre_llm_call(session_id="s1", turn_id="t3")
    plugin._on_post_api_request(
        session_id="s1", turn_id="t3", usage={"output_tokens": 999999}
    )
    plugin._on_transform_llm_output(response_text="done", session_id="s1")
    assert plugin._debt() == 30


def test_subagent_bonus(plugin):
    plugin._on_pre_llm_call(session_id="parent", turn_id="t1")
    plugin._on_subagent_stop(parent_session_id="parent")
    plugin._on_post_api_request(
        session_id="parent", turn_id="t1", usage={"output_tokens": 2000}
    )
    result = plugin._on_transform_llm_output(response_text="done", session_id="parent")
    assert "6 reps this turn" in result


def test_slash_command_uses_profile_ledger(plugin):
    plugin._append_ledger(7, 0, "earn")
    assert "owed: 7" in plugin._handle_slash("")
    assert "paid 3. 4 still owed." in plugin._handle_slash("3")
    assert "owed: 4" in plugin._handle_slash("status")


def test_registers_hooks_and_commands(plugin):
    class Ctx:
        def __init__(self):
            self.hooks = []
            self.commands = []

        def register_hook(self, name, callback):
            self.hooks.append(name)

        def register_command(self, name, **kwargs):
            self.commands.append(name)

    ctx = Ctx()
    plugin.register(ctx)
    assert set(ctx.hooks) == {
        "pre_llm_call",
        "post_api_request",
        "transform_llm_output",
        "subagent_stop",
    }
    assert set(ctx.commands) == {"pu", "pushups"}
