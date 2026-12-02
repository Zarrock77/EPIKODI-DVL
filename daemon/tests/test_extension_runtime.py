"""The launch flags and the environment of an extension, and where Deno is found (#381)."""

import sys
import tomllib
from pathlib import Path

import pytest

from mediad import config
from mediad.extensions import runtime
from mediad.extensions.runtime import DENY_NET, HARDENING, find_deno, launch_command

DENO, ENTRY = Path("/opt/dvl/deno"), Path("/x/ext/main.ts")
DATA, DENO_DIR = Path("/x/data/org.dvl.a"), Path("/x/deno")
FORBIDDEN = ("-A", "-P", "--allow-all", "--allow-run", "--allow-ffi", "--allow-sys", "--allow-env", "--allow-hrtime")
ALL = ["network:api.example.com", "network:cdn.example.org", "storage", "library.read", "library.write",
       "player.control", "widget"]  # fmt: skip


def _flags(permissions):
    argv, _ = launch_command(DENO, ENTRY, DATA, DENO_DIR, permissions)
    assert argv[:2] == [str(DENO), "run"] and argv[-1] == str(ENTRY)
    return argv[2:-1]


def test_no_permission_gives_only_the_hardening_flags():
    assert _flags([]) == [*HARDENING, f"--deny-net={DENY_NET}", "--v8-flags=--max-old-space-size=128"]


def test_network_permissions_allow_their_hosts_on_443_only():
    assert "--allow-net=api.example.com:443,cdn.example.org:443" in _flags(ALL[:2])
    assert f"--deny-net={DENY_NET}" in _flags(ALL[:2])  # the local network stays refused


def test_storage_allows_the_data_folder_only():
    flags = _flags(["storage"])
    assert [f for f in flags if f.startswith("--allow")] == [f"--allow-read={DATA}", f"--allow-write={DATA}"]


def test_the_api_permissions_add_no_flag():
    assert _flags(["library.read", "library.write", "player.control", "widget"]) == _flags([])


@pytest.mark.parametrize("permissions", [[], ALL, ["storage"], ALL[:1]])
def test_the_forbidden_flags_never_appear(permissions):
    for flag in _flags(permissions):
        assert not flag.startswith(FORBIDDEN), flag
        assert flag not in ("--allow-read", "--allow-write", "--allow-net"), "an unscoped permission"


def test_the_environment_holds_no_secret_of_the_daemon(monkeypatch):
    monkeypatch.setenv("MEDIAD_LOCAL_TOKEN", "local-secret")
    monkeypatch.setenv("TMDB_READ_TOKEN", "tmdb-secret")
    monkeypatch.setenv("PATH", "/usr/bin")
    _, env = launch_command(DENO, ENTRY, DATA, DENO_DIR, ALL)
    assert set(env) - {"SystemRoot"} == {"PATH", "DENO_DIR", "NO_COLOR"}
    assert env["DENO_DIR"] == str(DENO_DIR) and env["NO_COLOR"] == "1"
    assert "secret" not in repr(env)


def test_deno_is_found_where_it_is_configured_or_next_to_the_executable(tmp_path, monkeypatch):
    binary = tmp_path / runtime.DENO_NAME
    assert find_deno(binary) is None  # MEDIAD_DENO set but missing: no other place is tried
    binary.write_bytes(b"")
    assert find_deno(binary) == binary
    monkeypatch.setattr(sys, "frozen", True, raising=False)
    monkeypatch.setattr(sys, "executable", str(tmp_path / "mediad.exe"))
    assert find_deno(None) == binary


def test_mediad_deno_is_read_from_the_environment(tmp_path):
    assert config.load({"MEDIAD_DENO": str(tmp_path / "deno")}).deno == tmp_path / "deno"
    assert config.load({}).deno is None


def test_the_pin_has_a_hash_for_each_asset():
    pin = tomllib.loads((Path(__file__).parents[1] / "scripts" / "deno.toml").read_text(encoding="utf-8"))
    assert pin["version"] == "2.9.8"
    for asset in pin["assets"].values():
        assert asset["file"].endswith(".zip") and len(asset["sha256"]) == 64
