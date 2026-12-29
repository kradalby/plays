"""Runs the real play and inventory with every Windows module stubbed.

Never connects anywhere: stubs run on the controller, and the extra variables
below outrank the inventory.
"""

import json
import os
import shutil
import subprocess
import threading
from collections.abc import Callable
from dataclasses import dataclass
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from typing import Any

import ansible_collections
import pytest

type Play = Callable[..., Run]

HERE = Path(__file__).parent
ROOT = HERE.parent.parent
REAL = Path(next(iter(ansible_collections.__path__)))
PASSWORD = "correct-horse-battery"
RELEASE = {
    "tag_name": "v2.0.0",
    "assets": [
        {
            "name": "TailRemote-2.0.0-windows-x64-setup.exe",
            "digest": "sha256:" + "a" * 64,
        }
    ],
}
RESULTS = {
    "win_service_info": {"exists": True, "services": [{"state": "started"}]},
    "win_reg_stat": {"exists": True, "value": "2.0.0"},
    "win_hostname": {"reboot_required": False},
    "win_updates": {"reboot_required": False},
    "win_chocolatey": {"rc": 0},
    "win_command": {"rc": 0, "stdout_lines": ["git|1|2|false"]},
    "win_powershell": {"result": "stubbed"},
}
RENAMED = {"win_hostname": {"changed": True, "reboot_required": True}}


@dataclass
class Run:
    returncode: int
    output: str
    calls: list[tuple[str, str, dict[str, Any]]]

    @property
    def modules(self) -> list[str]:
        return [module for module, _, _ in self.calls]

    @property
    def tasks(self) -> list[str]:
        return [task for _, task, _ in self.calls]


@pytest.fixture(scope="session")
def collections(tmp_path_factory: pytest.TempPathFactory) -> Path:
    root = tmp_path_factory.mktemp("collections")
    for name in ("ansible/windows", "chocolatey/chocolatey"):
        actions = root / "ansible_collections" / name / "plugins/action"
        actions.mkdir(parents=True)
        for module in (REAL / name / "plugins/modules").glob("win_*.py"):
            shutil.copy(HERE / "stub_action.py", actions / module.name)
    return root


@pytest.fixture
def play(collections: Path, tmp_path: Path) -> Play:
    def run(
        *args: str,
        results: dict[str, Any] | None = None,
        release: dict[str, Any] | None = RELEASE,
        password: str = "",
        **variables: Any,
    ) -> Run:
        class Handler(BaseHTTPRequestHandler):
            def do_GET(self) -> None:
                self.send_response(200 if release else 503)
                self.send_header("Content-Type", "application/json")
                self.end_headers()
                self.wfile.write(json.dumps(release).encode())

            def log_message(self, format: str, *args: Any) -> None:
                pass

        server = HTTPServer(("127.0.0.1", 0), Handler)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        log = tmp_path / "calls"
        log.write_text("")
        variables |= {
            "ansible_connection": "local",
            "ansible_host": "127.0.0.1",
            "ansible_shell_type": "sh",
            "win_tailremote_release_url": f"http://127.0.0.1:{server.server_port}",
        }
        command = ["ansible-playbook", "plays/bootstrap_win.yaml", *args]
        done = subprocess.run(
            [*command, "-e", json.dumps(variables)],
            cwd=ROOT,
            check=False,
            capture_output=True,
            text=True,
            timeout=100,
            env=os.environ
            | {
                "ANSIBLE_CONFIG": str(ROOT / "ansible.cfg"),
                "ANSIBLE_COLLECTIONS_PATH": str(collections),
                "STUB_REAL": str(REAL),
                "STUB_LOG": str(log),
                "STUB_RESULTS": json.dumps(RESULTS | (results or {})),
                "WIN_RESTIC_PASSWORD": password,
            },
        )
        server.shutdown()
        output = done.stdout + done.stderr
        assert "STUB" not in output, output
        calls = [tuple(json.loads(line)) for line in log.read_text().splitlines()]
        return Run(done.returncode, output, calls)

    return run


def test_check_mode_completes(play: Play) -> None:
    done = play("--check")
    assert done.returncode == 0, done.output
    assert "win_reboot" not in done.modules
    assert "Store the verified repository password outside the task definition" not in done.tasks


def test_apply_stores_password_after_verifying_and_hides_it(play: Play) -> None:
    done = play("-vvv", "--diff", password=PASSWORD)
    assert done.returncode == 0, done.output
    assert PASSWORD not in done.output
    verify = done.tasks.index("Verify the repository before replacing any working configuration")
    store = done.tasks.index("Store the verified repository password outside the task definition")
    assert verify < store < done.modules.index("win_scheduled_task")


def test_failed_verification_keeps_the_working_backup(play: Play) -> None:
    failed = {"Verify the repository before replacing any working configuration": {"failed": True}}
    done = play(password=PASSWORD, results=failed)
    assert done.returncode != 0
    assert done.tasks[-1] == next(iter(failed))
    assert "win_copy" not in done.modules
    assert "win_scheduled_task" not in done.modules


def test_remote_access_comes_first_and_runs_alone(play: Play) -> None:
    done = play()
    alone = play("--tags", "remote_access")
    assert alone.returncode == 0, alone.output
    assert alone.calls
    assert done.tasks[: len(alone.tasks)] == alone.tasks
    assert not {"win_updates", "win_chocolatey", "win_hostname"} & set(alone.modules)


def test_release_server_down_still_repairs_tailremote(play: Play) -> None:
    done = play("--tags", "remote_access", release=None)
    assert done.returncode != 0
    assert "Ensure TailRemote starts automatically" in done.tasks
    assert "Keep Direct Network disabled even after interactive changes" in done.tasks


@pytest.mark.parametrize(
    ("installed", "upgrades"), [("1.9.9", True), ("2.0.0", False), ("10.0.0", False)]
)
def test_tailremote_only_upgrades(play: Play, installed: str, upgrades: bool) -> None:
    version = {"win_reg_stat": {"exists": True, "value": installed}}
    done = play("--tags", "remote_access", results=version)
    assert done.returncode == 0, done.output
    packages = [call[2] for call in done.calls if call[0] == "win_package"]
    assert [p["checksum"] for p in packages] == ["a" * 64] * upgrades


def test_tailremote_requires_a_sha256_digest(play: Play) -> None:
    release = RELEASE | {"assets": [RELEASE["assets"][0] | {"digest": "sha1:" + "a" * 40}]}
    missing = {"win_reg_stat": {"exists": False}, "win_service_info": {"exists": False}}
    done = play("--tags", "remote_access", release=release, results=missing)
    assert "TASK [win_tailremote : Require a single release asset" in done.output
    assert done.returncode != 0
    assert "win_package" not in done.modules


@pytest.mark.parametrize(
    ("args", "variables", "reboots"),
    [
        ([], {}, False),
        ([], {"win_update_reboot": True}, True),
        (["--check"], {"win_update_reboot": True}, False),
    ],
)
def test_reboot_needs_opt_in(
    play: Play, args: list[str], variables: dict[str, Any], reboots: bool
) -> None:
    done = play(*args, results=RENAMED, **variables)
    assert done.returncode == 0, done.output
    assert ("win_reboot" in done.modules) == reboots
    updates = next(call[2] for call in done.calls if call[0] == "win_updates")
    assert updates["reboot"] == variables.get("win_update_reboot", False)


@pytest.mark.parametrize(
    ("variables", "module", "reason"),
    [
        (
            {"win_restic_time": "25:00"},
            "win_scheduled_task",
            "Verify repository, backup paths and schedule",
        ),
        (
            {"win_restic_repository": "/local"},
            "win_scheduled_task",
            "Verify repository, backup paths and schedule",
        ),
        (
            {"win_restic_sources": []},
            "win_scheduled_task",
            "Verify repository, backup paths and schedule",
        ),
        ({"win_debloat_apps": ["Microsoft.*"]}, "win_package", "Require exact package names"),
        (
            {"win_consumer_esu_mode": "enrol"},
            "win_updates",
            "value of win_consumer_esu_mode must be one of",
        ),
        (
            {"win_auto_login_state": "on"},
            "win_auto_logon",
            "value of win_auto_login_state must be one of",
        ),
    ],
)
def test_bad_settings_stop_the_role(
    play: Play, variables: dict[str, Any], module: str, reason: str
) -> None:
    done = play(**variables)
    assert done.returncode != 0
    assert reason in done.output.split("TASK [")[-1]
    assert module not in done.modules
