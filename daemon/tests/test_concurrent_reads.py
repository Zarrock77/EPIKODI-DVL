"""The home screen asks for its rows at the same time, possibly while a source is being indexed (#432)."""

import asyncio
import inspect

import httpx
from authed import LOCAL, LOCAL_HEADERS
from fastapi.routing import APIRoute

from mediad.api.app import create_app
from mediad.db import open_database
from mediad.profiles.progress import save_progress

# What the desktop home screen sends at once: pages of series and movies, continue watching, the settings.
HOME = (
    "/series?limit=20",
    "/series?limit=20&offset=20",
    "/movies?limit=20",
    "/movies?limit=20&offset=20",
    "/movies?limit=20&sort=added_at&order=desc",
    "/continue-watching?limit=20",
    "/profiles/1/settings",
)


def _add_files(folder, first, last):
    for n in range(first, last):
        (folder / f"Movie {n:04d} (2000).mkv").write_bytes(b"")
        (folder / f"Show {n:04d} S01E01.mkv").write_bytes(b"")


def _save_progress(db_path, count):
    """A resume point of profile 1 in `count` files, so that /continue-watching has rows to count."""
    db = open_database(db_path)  # a second connection, closed before the daemon serves anything
    try:
        for (media_id,) in db.execute("SELECT id FROM media ORDER BY id LIMIT ?", (count,)).fetchall():
            save_progress(db, 1, media_id, position_ms=60_000, duration_ms=600_000)
    finally:
        db.close()


def test_home_screen_requests_during_an_index_run(tmp_path):
    folder = tmp_path / "library"
    folder.mkdir()
    _add_files(folder, 0, 50)
    app = create_app(LOCAL, db_path=tmp_path / "data" / "mediad.db")

    async def scenario():
        transport = httpx.ASGITransport(app=app, raise_app_exceptions=False)
        async with httpx.AsyncClient(transport=transport, base_url="http://daemon", headers=LOCAL_HEADERS) as client:
            source = {"kind": "local", "url": str(folder), "name": "Disk", "content": "mixed"}
            created = await client.post("/sources", json=source)  # indexes it before it returns
            assert created.status_code == 201
            assert (await client.post("/profiles/1/activate")).status_code == 200
            _save_progress(tmp_path / "data" / "mediad.db", 3)
            _add_files(folder, 50, 300)
            index = asyncio.create_task(client.post(f"/sources/{created.json()['id']}/index"))
            totals, rounds = set(), 0
            while not index.done() or rounds < 20:
                for url, answer in zip(HOME, await asyncio.gather(*map(client.get, HOME)), strict=True):
                    assert answer.status_code == 200, f"{url}: {answer.status_code}"
                    body = answer.json()
                    if "total" in body:
                        expected = max(0, min(body["limit"], body["total"] - body["offset"]))
                        assert len(body["items"]) == expected, f"{url}: total {body['total']}"
                    if url.startswith("/continue-watching"):
                        assert body["total"] == 3, "the resume points of profile 1 must all be listed"
                    if url.startswith("/movies"):
                        totals.add(body["total"])
                rounds += 1
            assert (await index).status_code == 202
            assert (await client.get("/movies")).json()["total"] == 300
            return totals

    totals = asyncio.run(scenario())
    assert totals <= {50, 300}, "a page read the index run before it was committed"
    assert 50 in totals  # the requests did overlap the run


def test_no_catalogue_route_runs_in_a_worker_thread():
    """A plain `def` route would share the database connection with the event loop thread."""
    app = create_app(LOCAL)
    routes = [r for r in app.routes if isinstance(r, APIRoute) and "catalogue" in r.tags]
    assert routes
    assert [r.path for r in routes if not inspect.iscoroutinefunction(r.endpoint)] == []
