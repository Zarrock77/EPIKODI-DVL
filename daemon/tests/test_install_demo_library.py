"""The demo library install script, offline: downloads are served from memory."""

import hashlib
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "scripts"))
import demo_webdav  # noqa: E402
import install_demo_library as script  # noqa: E402

CONTENT = {"https://x/film": b"film", "https://x/srt": b"subs", "https://x/song": b"song"}


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


MANIFEST = f"""
schema = 1

[[video]]
id = "film"
title = "A Film"
year = 2020
author = "Studio"
licence = "CC BY 4.0"
licence_url = "https://cc/by4"
licence_source = "https://studio/licence"
source = "https://studio/film"
url = "https://x/film"
size = 4
sha256 = "{sha(b"film")}"
reduced = true
install = "Films/A Film (2020).mp4"

[[video.extra]]
what = "English subtitles"
url = "https://x/srt"
size = 4
sha256 = "{sha(b"subs")}"
install = "Films/A Film (2020).en.srt"

[[track]]
id = "song"
artist = "Singer"
album = "Album"
title = "Song"
licence = "CC0 1.0"
licence_url = "https://cc/zero"
licence_source = "https://singer/licence"
source = "https://singer/album"
url = "https://x/song"
size = 4
sha256 = "{sha(b"song")}"
reduced = false
install = "Music/Singer/Song.mp3"

[[podcast]]
id = "show"
title = "Show"
author = "Host"
licence = "CC BY-SA 4.0"
licence_source = "https://show/about"
source = "https://show"
feed = "https://show/rss"
"""


@pytest.fixture
def downloads(tmp_path, monkeypatch):
    """Point the script at a small manifest and record every URL it downloads."""
    manifest = tmp_path / "demo_library.toml"
    manifest.write_text(MANIFEST, encoding="utf-8")
    monkeypatch.setattr(script, "MANIFEST", manifest)
    served = dict(CONTENT)
    calls = []

    def fake_download(url, dest):
        calls.append(url)
        if url not in served:
            raise OSError("unreachable")
        dest.write_bytes(served[url])

    monkeypatch.setattr(script, "download", fake_download)
    return calls, served


def run(target, *args):
    return script.main(["--target", str(target), *args])


def test_installs_every_file_at_its_install_path(tmp_path, downloads):
    target = tmp_path / "lib"
    assert run(target) == 0
    assert (target / "Films/A Film (2020).mp4").read_bytes() == b"film"
    assert (target / "Films/A Film (2020).en.srt").read_bytes() == b"subs"
    assert (target / "Music/Singer/Song.mp3").read_bytes() == b"song"
    assert not list(target.rglob("*.part"))


def test_second_run_downloads_nothing(tmp_path, downloads):
    calls, _ = downloads
    run(tmp_path / "lib")
    calls.clear()
    assert run(tmp_path / "lib") == 0
    assert calls == []


def test_partial_or_damaged_files_are_downloaded_again(tmp_path, downloads):
    calls, _ = downloads
    target = tmp_path / "lib"
    (target / "Films").mkdir(parents=True)
    (target / "Films/A Film (2020).mp4").write_bytes(b"fi")  # cut short
    (target / "Films/A Film (2020).en.srt").write_bytes(b"bad!")  # right size, wrong content
    (target / "Films/A Film (2020).mp4.part").write_bytes(b"f")  # left by an interrupted run
    assert run(target) == 0
    assert (target / "Films/A Film (2020).mp4").read_bytes() == b"film"
    assert (target / "Films/A Film (2020).en.srt").read_bytes() == b"subs"
    assert not (target / "Films/A Film (2020).mp4.part").exists()
    assert sorted(calls) == sorted(CONTENT)


def test_wrong_checksum_is_reported_and_not_installed(tmp_path, downloads, capsys):
    _, served = downloads
    served["https://x/film"] = b"evil"  # right size, other content
    target = tmp_path / "lib"
    assert run(target) == 1
    assert not (target / "Films/A Film (2020).mp4").exists()
    assert not (target / "Films/A Film (2020).mp4.part").exists()
    assert "wrong SHA-256" in capsys.readouterr().err


def test_one_failure_does_not_stop_the_others(tmp_path, downloads, capsys):
    _, served = downloads
    del served["https://x/film"]
    target = tmp_path / "lib"
    assert run(target) == 1
    assert (target / "Films/A Film (2020).en.srt").exists()
    assert (target / "Music/Singer/Song.mp3").exists()
    out = capsys.readouterr()
    assert "2 downloaded, 0 already present, 1 failed" in out.out
    assert "Failed: film." in out.err


def test_reduced_installs_only_the_marked_items(tmp_path, downloads, capsys):
    calls, _ = downloads
    assert run(tmp_path / "lib", "--reduced") == 0
    assert sorted(calls) == ["https://x/film", "https://x/srt"]  # the extra follows its video
    assert "2 files, 0 MB (full library 0 MB)" in capsys.readouterr().out


def test_licence_file_lists_every_item_and_the_podcasts(tmp_path, downloads):
    target = tmp_path / "lib"
    run(target)
    text = (target / "LICENCES.md").read_text(encoding="utf-8")
    assert "**A Film (2020)**, Studio. Licence: [CC BY 4.0](https://cc/by4)" in text
    assert "checked at <https://studio/licence>. Source: <https://studio/film>" in text
    assert "**Song**, Singer, album Album. Licence: [CC0 1.0](https://cc/zero)" in text
    assert "**Show**, Host. Licence: [CC BY-SA 4.0](https://show/about)" in text
    assert "Feed: <https://show/rss>" in text


def test_reduced_licence_file_leaves_out_what_is_not_installed(tmp_path, downloads):
    run(tmp_path / "lib", "--reduced")
    text = (tmp_path / "lib" / "LICENCES.md").read_text(encoding="utf-8")
    assert "A Film" in text and "Show" in text and "Song" not in text


def test_real_manifest_has_every_field_the_script_reads():
    import tomllib

    manifest = tomllib.loads((Path(script.__file__).with_name("demo_library.toml")).read_text(encoding="utf-8"))
    items = script.files(manifest)
    assert all({"id", "url", "size", "sha256", "install", "reduced"} <= item.keys() for item in items)
    assert len({item["install"] for item in items}) == len(items)
    script.licences(manifest, items)  # every video, track and podcast has its licence fields


def test_webdav_demo_server_keeps_an_installed_library_as_is(tmp_path):
    (tmp_path / "LICENCES.md").write_text("installed")
    demo_webdav.create_empty_files(tmp_path)
    assert [p.name for p in tmp_path.iterdir()] == ["LICENCES.md"]
    other = tmp_path / "empty"
    demo_webdav.create_empty_files(other)
    assert (other / demo_webdav.FILES[0]).exists()
