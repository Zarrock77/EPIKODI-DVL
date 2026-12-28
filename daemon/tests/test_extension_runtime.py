"""The launch flags and the environment of an extension, and where Deno is found (#381)."""

import sys
import tomllib
from pathlib import Path

import pytest

from mediad import config
from mediad.extensions import runtime
from mediad.extensions.runtime import DENY_NET, HARDENING, WEB_STORAGE, find_deno, launch_command, prepare_deno_dir

DENO, ENTRY = Path("/opt/dvl/deno"), Path("/x/ext/main.ts")
DENO_DIR = Path("/x/deno")
FORBIDDEN = ("-A", "-P", "--allow-all", "--allow-run", "--allow-ffi", "--allow-sys", "--allow-env", "--allow-hrtime")
ALL = ["network:api.example.com", "network:cdn.example.org", "storage", "library.read", "library.write",
       "library.add", "playback.read", "player.control", "widget"]  # fmt: skip


def _flags(permissions):
    argv, _ = launch_command(DENO, ENTRY, DENO_DIR, permissions)
    assert argv[:2] == [str(DENO), "run"] and argv[-1] == str(ENTRY)
    return argv[2:-1]


def test_no_permission_gives_only_the_hardening_flags():
    assert _flags([]) == [*HARDENING, f"--deny-net={DENY_NET}", "--v8-flags=--max-old-space-size=128"]


def test_network_permissions_allow_their_hosts_on_443_only():
    assert "--allow-net=api.example.com:443,cdn.example.org:443" in _flags(ALL[:2])
    assert f"--deny-net={DENY_NET}" in _flags(ALL[:2])  # the local network stays refused


def test_storage_allows_the_data_folder_only_as_the_working_folder():
    # `.`: the process runs in its data folder, and a path holding a comma would be split by Deno.
    flags = _flags(["storage"])
    assert [f for f in flags if f.startswith("--allow")] == ["--allow-read=.", "--allow-write=."]


def test_the_unspecified_ipv6_address_is_denied_like_the_loopback():
    assert {"[::1]", "[::]"} <= set(DENY_NET.split(","))  # `[::]` reaches the loopback on Linux


def test_a_local_module_outside_the_extension_folder_is_found(tmp_path):
    code = tmp_path / "extensions" / "org.dvl.a"
    (code / "lib").mkdir(parents=True)
    secret = tmp_path / "secret.json"
    graph = {
        "roots": [(code / "main.ts").as_uri()],
        "modules": [
            {"kind": "esm", "specifier": (code / "main.ts").as_uri(), "dependencies": [
                {"specifier": "./lib/a.ts", "code": {"specifier": (code / "lib" / "a.ts").as_uri()}},
                {"specifier": "../../secret.json", "code": {"specifier": secret.as_uri()}},
            ]},
            {"kind": "esm", "specifier": (code / "lib" / "a.ts").as_uri()},
            {"kind": "asserted", "specifier": secret.as_uri()},
            {"kind": "external", "specifier": "https://deno.land/x/mod.ts"},
            {"kind": "node", "specifier": "node:fs"},
        ],
        "redirects": {},
    }  # fmt: skip
    assert runtime.outside_modules(graph, code, code / "main.ts") == [str(secret)]
    inside = [{"kind": "esm", "specifier": (code / "main.ts").as_uri()}, graph["modules"][1]]
    assert runtime.outside_modules({"modules": inside}, code, code / "main.ts") == []
    # Deno read `C:\...` as a URL of scheme `c:`: no local root, so the imports are unknown
    external = {"modules": [{"kind": "external", "specifier": str(code / "main.ts")}]}
    assert runtime.outside_modules(external, code, code / "main.ts") is None


def test_the_api_permissions_add_no_flag():
    assert _flags(
        ["library.read", "library.write", "library.add", "playback.read", "player.control", "widget"]
    ) == _flags([])


@pytest.mark.parametrize("permissions", [[], ALL, ["storage"], ALL[:1]])
def test_the_forbidden_flags_never_appear(permissions):
    for flag in _flags(permissions):
        assert not flag.startswith(FORBIDDEN), flag
        assert flag not in ("--allow-read", "--allow-write", "--allow-net"), "an unscoped permission"


def test_without_storage_a_file_closes_the_web_storage(tmp_path):
    closed, open_ = tmp_path / "org.dvl.a", tmp_path / "org.dvl.b"
    for _ in range(2):  # at each start
        prepare_deno_dir(closed, ["widget", "network:api.example.com"])
        prepare_deno_dir(open_, ["storage"])
    assert (closed / WEB_STORAGE).read_bytes() == b""
    assert list(open_.iterdir()) == []  # Deno makes the folder when it needs it


def test_web_storage_already_there_refuses_the_start_without_storage(tmp_path):
    (tmp_path / WEB_STORAGE).mkdir()
    with pytest.raises(OSError):
        prepare_deno_dir(tmp_path, [])


def test_the_environment_holds_no_secret_of_the_daemon(monkeypatch):
    monkeypatch.setenv("MEDIAD_LOCAL_TOKEN", "local-secret")
    monkeypatch.setenv("TMDB_READ_TOKEN", "tmdb-secret")
    monkeypatch.setenv("PATH", "/usr/bin")
    _, env = launch_command(DENO, ENTRY, DENO_DIR, ALL)
    assert set(env) - {"SystemRoot"} == {"PATH", "DENO_DIR", "DENO_DISABLE_NODE_SHIM", "NO_COLOR"}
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
