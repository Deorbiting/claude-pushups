from __future__ import annotations

import os
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent


def _env(
    tmp_path: Path, hermes_home: Path | None = None
) -> tuple[dict[str, str], Path]:
    home = tmp_path / "home"
    bin_dir = tmp_path / "bin"
    bin_dir.mkdir(parents=True)
    log = tmp_path / "hermes.log"
    stub = bin_dir / "hermes"
    stub.write_text(
        "#!/usr/bin/env bash\n"
        'printf \'%s|%s\\n\' "${HERMES_HOME:-}" "$*" >> "$HERMES_TEST_LOG"\n',
        encoding="utf-8",
    )
    stub.chmod(0o755)
    env = os.environ.copy()
    env.update(
        HOME=str(home),
        PATH=f"{bin_dir}:{env['PATH']}",
        HERMES_TEST_LOG=str(log),
    )
    if hermes_home is None:
        env.pop("HERMES_HOME", None)
    else:
        env["HERMES_HOME"] = str(hermes_home)
    return env, log


def _run(
    script: str, *args: str, env: dict[str, str]
) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [str(ROOT / script), *args],
        env=env,
        text=True,
        capture_output=True,
        check=True,
    )


def test_explicit_profile_overrides_inherited_hermes_home(tmp_path):
    inherited = tmp_path / "inherited-profile"
    env, log = _env(tmp_path, inherited)

    _run("install-hermes.sh", "development", env=env)

    expected = tmp_path / "home/.hermes/profiles/development"
    assert (expected / "plugins/claude_pushups").resolve() == ROOT
    assert not (inherited / "plugins/claude_pushups").exists()
    assert log.read_text(encoding="utf-8").strip() == (
        f"{expected}|plugins enable claude_pushups"
    )


def test_inherited_hermes_home_is_used_without_profile_argument(tmp_path):
    inherited = tmp_path / "active-profile"
    env, log = _env(tmp_path, inherited)

    _run("install-hermes.sh", env=env)

    assert (inherited / "plugins/claude_pushups").resolve() == ROOT
    assert log.read_text(encoding="utf-8").strip() == (
        f"{inherited}|plugins enable claude_pushups"
    )


def test_explicit_default_overrides_inherited_hermes_home(tmp_path):
    inherited = tmp_path / "active-profile"
    env, log = _env(tmp_path, inherited)

    _run("install-hermes.sh", "default", env=env)

    expected = tmp_path / "home/.hermes"
    assert (expected / "plugins/claude_pushups").resolve() == ROOT
    assert not (inherited / "plugins/claude_pushups").exists()
    assert log.read_text(encoding="utf-8").strip() == (
        f"{expected}|plugins enable claude_pushups"
    )


def test_rejects_unsafe_profile_names(tmp_path):
    env, log = _env(tmp_path)

    for script in ("install-hermes.sh", "uninstall-hermes.sh"):
        result = subprocess.run(
            [str(ROOT / script), "../escape"],
            env=env,
            text=True,
            capture_output=True,
            check=False,
        )
        assert result.returncode == 2
        assert "invalid Hermes profile name" in result.stderr

    assert not log.exists()
    assert not (tmp_path / "home/.hermes/escape").exists()


def test_uninstall_preserves_ledger(tmp_path):
    env, log = _env(tmp_path)
    _run("install-hermes.sh", env=env)
    ledger = tmp_path / "home/.hermes/pushups/ledger"
    ledger.write_text("+7\t0\tearn\t2026-08-01\n", encoding="utf-8")

    _run("uninstall-hermes.sh", env=env)

    assert ledger.read_text(encoding="utf-8").startswith("+7")
    assert not (tmp_path / "home/.hermes/plugins/claude_pushups").exists()
    assert "plugins disable claude_pushups" in log.read_text(encoding="utf-8")
