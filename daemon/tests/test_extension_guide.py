"""docs/extensions/permissions.md (#143) and lifecycle.md (#145) say what the code does."""

import asyncio
import json
import re
import time
from pathlib import Path

import pytest
from extension_package import SDK, manifest, write_package

from mediad.db import open_database
from mediad.extensions import limits, manager, rpc, runtime
from mediad.extensions.manifest import PERMISSIONS

DOCS = Path(__file__).resolve().parents[2] / "docs" / "extensions"
# A site that answers once, then never again: the tests are offline.
SITE = b"""
let asked = 0;
globalThis.fetch = (_url, { signal }) =>
  ++asked === 1
    ? Promise.resolve(Response.json({ current: { temperature_2m: 13.6 } }))
    : new Promise((_, reject) => signal.addEventListener("abort", () => reject(signal.reason)));
"""


def table(page: str, title: str) -> dict[str, list[str]]:
    """The first table under `## title`: its first cells, and the other cells of their rows."""
    section = (DOCS / page).read_text(encoding="utf-8").partition(f"\n## {title}\n")[2].partition("\n## ")[0]
    rows = [[cell.strip() for cell in line.strip("|").split("|")] for line in section.splitlines() if line[:1] == "|"]
    return {first: others for first, *others in rows[2:]}


def test_every_permission_is_on_the_page():
    listed = [re.fullmatch(r"\[`(.+)`\]\(#.+\)", cell)[1] for cell in table("permissions.md", "The permissions")]
    assert sorted(listed) == sorted(["network:<host>", *PERMISSIONS])


@pytest.mark.parametrize(
    ("what", "limit"),
    [
        ("Time to answer the daemon", f"{rpc.CALL_TIMEOUT:g} s; {manager.INITIALIZE_TIMEOUT:g} s for `initialize`"),
        ("Time to answer `shutdown`, then end", f"{manager.STOP_GRACE:g} s"),
        (
            "Messages that wait for the extension to read them",
            f"{rpc.NOTIFY_QUEUE}, or one for {rpc.SEND_TIMEOUT:g} s",
        ),
        ("Calls to the daemon", f"{rpc.RATE} a second"),
        ("Messages to the daemon, its answers excepted", f"{rpc.MAX_MESSAGES} a second"),
        ("Size of one message", f"{rpc.MAX_LINE // limits.MB} MiB"),
        ("JavaScript memory", f"{runtime.HEAP_MB} MB"),
        ("Memory of the process", f"{limits.MAX_MEMORY // limits.MB} MB, measured every {limits.INTERVAL:g} s"),
        ("CPU", f"{limits.MAX_CPU:.0%} of one core, on average over {limits.CPU_WINDOW:g} s".replace("%", " %")),
        ("Lines in the log", f"{rpc.STDERR_RATE} a second"),
        ("Length of a line in the log", f"{rpc.STDERR_LINE} characters"),
    ],
)
def test_the_limits_are_those_of_the_code(what, limit):
    assert table("lifecycle.md", "Limits")[what][0] == limit


def test_the_failures_are_those_of_the_code():
    assert set(table("lifecycle.md", "After a failure")) == {f"`{reason}`" for reason in rpc.Reason.__args__}
    assert (manager.MAX_FAILURES, manager.FAILURE_WINDOW) == (3, 5 * 60)  # « The third one within 5 minutes »


def test_the_example_keeps_its_last_good_result(tmp_path, deno):
    page = (DOCS / "lifecycle.md").read_text(encoding="utf-8")
    code = re.search(r'```ts title="main.ts"\n(.*?)```', page, re.S)[1].encode()
    fields = manifest(permissions=["widget", "network:api.open-meteo.com"])
    files = {"manifest.json": json.dumps(fields).encode(), "main.ts": SITE + code, "dvl.ts": SDK.read_bytes()}
    package = write_package(tmp_path / "weather.dvlx", files)
    db = open_database(tmp_path / "library.db")

    async def main():
        extensions = manager.ExtensionManager(db, tmp_path / "data", deno, lambda *_, **__: None)
        try:
            await extensions.install(package, fields["permissions"])
            for _ in range(200):
                if cards := extensions.widget_list():
                    break
                await asyncio.sleep(0.05)
            assert [cards[0]["blocks"][1][key] for key in ("value", "unit")] == ["14", "°C"]
            before = time.monotonic()
            again = await extensions.call(fields["id"], "widget.render")
            assert time.monotonic() - before < rpc.CALL_TIMEOUT
            assert again["blocks"] == cards[0]["blocks"]  # the same temperature, and its time
        finally:
            await extensions.shutdown()

    asyncio.run(main())
    db.close()
