"""What a child profile sees of the library (#454): each rating against each maximum, and the cases without a
rating. That no route is forgotten is tested in test_parental_control.py."""

import pytest
from audio_samples import JPEG
from rated_library import (
    NOTES,
    PIN,
    RATINGS,
    SONG,
    UNKNOWN,
    VIDEOS,
    allowed_titles,
    build,
    change,
    episode_path,
    ids,
    movie_path,
    subtitle_path,
    watch_as_child,
)

from mediad.profiles.parental import MAX_AGE_RATINGS


@pytest.fixture
def client(tmp_path):
    return build(tmp_path)


def titles(client, route: str) -> list[str]:
    body = client.get(route).json()
    assert body["total"] == len(body["items"])  # what is hidden is not counted either
    return [item["title"] for item in body["items"]]


def files(client) -> set[str]:
    body = client.get("/media").json()
    assert body["total"] == len(body["items"])
    return {item["path"] for item in body["items"]}


def stream(client, path: str):
    return client.get("/sources/1/stream", params={"path": path})


@pytest.mark.parametrize("maximum", [*MAX_AGE_RATINGS, None])
def test_each_rating_against_each_maximum(client, tmp_path, maximum):
    movies = ids(tmp_path, "SELECT title, id FROM movie")
    series = ids(tmp_path, "SELECT title, id FROM series")
    seasons = ids(tmp_path, "SELECT s.title, n.id FROM season n JOIN series s ON s.id = n.series_id")
    if maximum is not None:
        watch_as_child(client, maximum)

    shown = allowed_titles(maximum)
    assert titles(client, "/movies") == shown
    assert titles(client, "/series") == [f"{title} Tales" for title in shown]
    for title in RATINGS:
        expected = 200 if title in shown else 404
        assert client.get(f"/movies/{movies[title]}").status_code == expected, title
        assert client.get(f"/series/{series[f'{title} Tales']}").status_code == expected, title
        assert client.get(f"/seasons/{seasons[f'{title} Tales']}/episodes").status_code == expected, title
        for path in (movie_path(title), episode_path(title)):
            assert stream(client, path).status_code == expected, path
            assert stream(client, subtitle_path(path)).status_code == expected, path


def test_a_hidden_item_answers_as_an_unknown_one(client, tmp_path):
    movies = ids(tmp_path, "SELECT title, id FROM movie")
    watch_as_child(client, 12)
    assert client.get(f"/movies/{movies['Abyss']}").json() == client.get("/movies/999").json()
    hidden, unknown = stream(client, movie_path("Abyss")), stream(client, "/Films/Nothing.mkv")
    assert (hidden.status_code, hidden.json()) == (unknown.status_code, unknown.json())


def test_a_video_not_recognised_is_hidden_from_a_child(client, tmp_path):
    (media_id,) = ids(tmp_path, "SELECT path, id FROM media WHERE path = ?", UNKNOWN).values()
    assert client.get("/media", params={"to_review": True}).json()["total"] == 1
    assert stream(client, UNKNOWN).status_code == 200

    watch_as_child(client, 16)
    assert client.get("/media", params={"to_review": True}).json()["total"] == 0
    assert client.get(f"/media/{media_id}/subtitles").status_code == 404
    assert stream(client, UNKNOWN).status_code == 404
    assert stream(client, subtitle_path(UNKNOWN)).status_code == 404


def test_a_child_has_all_the_music(client, tmp_path):
    (cover,) = ids(tmp_path, "SELECT title, cover_image_id FROM album").values()
    watch_as_child(client, 0)
    assert files(client) == {movie_path("Meadow"), episode_path("Meadow"), SONG}
    assert stream(client, SONG).status_code == 200
    for size in ("thumb", "large"):
        assert client.get(f"/images/{cover}", params={"size": size}).content == JPEG


def test_the_pages_only_count_what_is_shown(client):
    watch_as_child(client, 12)
    page = client.get("/movies", params={"limit": 2, "offset": 2, "order": "desc"}).json()
    assert ([movie["title"] for movie in page["items"]], page["total"]) == (["Meadow"], 3)


def test_a_child_continues_only_what_it_may_see(client, tmp_path):
    tom = watch_as_child(client, 12)
    change(
        tmp_path,
        "INSERT INTO progress (profile_id, media_id, position_ms, duration_ms, updated_at) "
        "SELECT ?, id, 60000, 600000, '2026-12-14' FROM media",
        tom,
    )
    body = client.get("/continue-watching").json()
    shown = allowed_titles(12)
    assert {item["title"] for item in body["items"]} == {*shown, *(f"{title} Tales" for title in shown)}
    assert body["total"] == 2 * len(shown)


def test_an_image_is_shown_with_one_of_its_items(client, tmp_path):
    movies = ids(tmp_path, "SELECT title, poster_image_id FROM movie")
    everything = ids(tmp_path, "SELECT url, id FROM image")
    for image_id in everything.values():
        assert client.get(f"/images/{image_id}?size=thumb").status_code == 200
    # A poster two movies share, one of them above the rating; an image nothing uses any more.
    change(tmp_path, "UPDATE movie SET poster_image_id = ? WHERE title = 'Storm'", movies["Abyss"])

    watch_as_child(client, 12)
    status = {url: client.get(f"/images/{i}?size=thumb").status_code for url, i in everything.items()}
    shown = {url.removeprefix("https://images.test/") for url, code in status.items() if code == 200}
    expected = {
        f"{t}{s}-{kind}.jpg" for t in allowed_titles(12) for s in ("", " Tales") for kind in ("poster", "backdrop")
    }
    expected |= {f"{title}-season.jpg" for title in allowed_titles(12)}
    cover = {url for url in shown if url.startswith("embedded:")}
    assert len(cover) == 1
    assert shown - cover == expected - {"Storm-poster.jpg"} | {"Abyss-poster.jpg"}


def test_a_child_only_streams_the_files_of_the_index(client):
    assert stream(client, NOTES).status_code == 200  # an adult profile: nothing changes
    watch_as_child(client, 12)
    assert stream(client, NOTES).status_code == 404
    # Another spelling of the path of a hidden file reaches the same file on Windows or on a share.
    for path in (
        movie_path("Abyss").lower(),
        "/Films//Abyss (2001).mkv",
        "/Films/Abyss (2001).mkv/",
        "/Films/Abyss (2001).mkv.",
    ):
        assert stream(client, path).status_code in (400, 404), path


def test_a_child_profile_changes_nothing_for_the_adult_one(client):
    everything = {*VIDEOS, SONG}
    assert files(client) == everything
    watch_as_child(client, 0)
    client.post("/profiles/1/activate", headers={"X-Profile-Pin": PIN})
    assert files(client) == everything
