"""Tiny audio files with tags, written by the tests: no media file is committed (#373).

Each builder writes the smallest valid header of its format, its tags and, when asked, a cover; the
audio itself is silence or zeros. Only what tinytag reads is built, by the format specifications:
ID3v2.3 and 2.4 (id3.org), FLAC (xiph.org/flac/format.html), Ogg and Opus (RFC 3533, RFC 7845) and
the MP4 `ilst` atoms (Apple QuickTime File Format).
"""

import struct
import zlib

JPEG = b"\xff\xd8\xff\xe0" + b"\x00\x10JFIF" + b"\x00" * 40 + b"\xff\xd9"
PNG = b"\x89PNG\r\n\x1a\n" + b"\x00\x00\x00\rIHDR" + b"\x00" * 17 + b"\x00\x00\x00\x00IEND\xaeB`\x82"

# One MPEG-1 Layer III frame: 128 kbit/s, 44.1 kHz, no padding: 417 bytes, 1152 samples.
MP3_FRAME = b"\xff\xfb\x90\x44" + b"\x00" * 413


def _syncsafe(n: int) -> bytes:
    return bytes([(n >> 21) & 0x7F, (n >> 14) & 0x7F, (n >> 7) & 0x7F, n & 0x7F])


def mp3(tags: dict[str, str] | None = None, version: int = 3, cover: bytes | None = None, frames: int = 40) -> bytes:
    """An MP3 with an ID3v2 tag: `tags` maps frame ids (TIT2, TPE1, TPE2, TALB, TRCK, TYER or TDRC, TCON) to text."""
    body = b""
    for frame_id, text in (tags or {}).items():
        # Version 2.4 may use UTF-8 (3); 2.3 needs UTF-16 with a BOM (1) for non-Latin-1 text.
        data = b"\x03" + text.encode() if version == 4 else b"\x01" + text.encode("utf-16")
        body += _id3_frame(frame_id, data, version)
    if cover is not None:
        mime = b"image/png" if cover.startswith(b"\x89PNG") else b"image/jpeg"
        body += _id3_frame("APIC", b"\x00" + mime + b"\x00\x03" + b"\x00" + cover, version)
    tag = b"ID3" + bytes([version, 0, 0]) + _syncsafe(len(body)) + body if body else b""
    return tag + MP3_FRAME * frames


def _id3_frame(frame_id: str, data: bytes, version: int) -> bytes:
    size = _syncsafe(len(data)) if version == 4 else struct.pack(">I", len(data))
    return frame_id.encode() + size + b"\x00\x00" + data


def broken_mp3() -> bytes:
    """An ID3v2.3 tag whose title frame announces 10 MB inside a 40-byte tag, then the audio."""
    frame = b"TIT2" + struct.pack(">I", 10_000_000) + b"\x00\x00\x01abc"
    return b"ID3\x03\x00\x00" + _syncsafe(40) + frame + b"\x00" * 26 + MP3_FRAME * 3


def _vorbis_comments(tags: dict[str, str]) -> bytes:
    vendor = b"tests"
    out = struct.pack("<I", len(vendor)) + vendor + struct.pack("<I", len(tags))
    for key, value in tags.items():
        entry = f"{key}={value}".encode()
        out += struct.pack("<I", len(entry)) + entry
    return out


def flac(tags: dict[str, str], cover: bytes | None = None, seconds: int = 2) -> bytes:
    """A FLAC stream: STREAMINFO, a VORBIS_COMMENT block with `tags` (TITLE, ARTIST...) and a PICTURE block."""
    rate, channels, bits, samples = 44100, 2, 16, 44100 * seconds
    packed = (rate << 44) | ((channels - 1) << 41) | ((bits - 1) << 36) | samples
    streaminfo = struct.pack(">HH", 4096, 4096) + b"\x00" * 6 + packed.to_bytes(8, "big") + b"\x00" * 16
    blocks = [(0, streaminfo), (4, _vorbis_comments(tags))]
    if cover is not None:
        mime = b"image/png" if cover.startswith(b"\x89PNG") else b"image/jpeg"
        picture = struct.pack(">II", 3, len(mime)) + mime + struct.pack(">I", 0)
        picture += struct.pack(">IIIII", 1, 1, 24, 0, len(cover)) + cover
        blocks.append((6, picture))
    out = b"fLaC"
    for i, (kind, data) in enumerate(blocks):
        last = 0x80 if i == len(blocks) - 1 else 0
        out += bytes([last | kind]) + len(data).to_bytes(3, "big") + data
    return out + b"\x00" * 64  # stands for the audio frames


def _ogg_crc(data: bytes) -> int:
    crc = 0
    for byte in data:
        crc ^= byte << 24
        for _ in range(8):
            crc = ((crc << 1) ^ 0x04C11DB7) if crc & 0x80000000 else crc << 1
            crc &= 0xFFFFFFFF
    return crc


def _ogg_page(packet: bytes, sequence: int, granule: int, flags: int) -> bytes:
    lacing = [255] * (len(packet) // 255) + [len(packet) % 255]
    header = b"OggS\x00" + bytes([flags]) + struct.pack("<qII", granule, 1, sequence) + b"\x00\x00\x00\x00"
    page = header + bytes([len(lacing)]) + bytes(lacing) + packet
    return page[:22] + struct.pack("<I", _ogg_crc(page)) + page[26:]


def opus(tags: dict[str, str], seconds: int = 3) -> bytes:
    """An Ogg Opus stream: the OpusHead and OpusTags pages, then one audio page that ends at `seconds`."""
    head = b"OpusHead" + bytes([1, 2]) + struct.pack("<HIhB", 312, 48000, 0, 0)
    pages = [
        _ogg_page(head, 0, 0, 0x02),
        _ogg_page(b"OpusTags" + _vorbis_comments(tags), 1, 0, 0),
        _ogg_page(b"\xfc" + b"\x00" * 20, 2, 312 + 48000 * seconds, 0x04),
    ]
    return b"".join(pages)


def opus_audio_page(sequence: int, granule: int, size: int = 4096) -> bytes:
    """One Ogg page of `size` bytes or so holding silence, to make an Opus file as long as a test needs."""
    return _ogg_page(b"\xfc" + b"\x00" * (size - 40), sequence, granule, 0)


def wav_with_a_lying_list_chunk(declared: int) -> bytes:
    """A 54-byte WAV whose LIST chunk declares `declared` bytes: its size is in the file, not trusted."""
    fmt = b"fmt " + struct.pack("<IHHIIHH", 16, 1, 2, 44100, 44100 * 4, 4, 16)
    body = b"WAVE" + fmt + b"LIST" + struct.pack("<I", declared) + b"INFO" + b"\x00" * 6
    return b"RIFF" + struct.pack("<I", len(body)) + body


def _atom(kind: bytes, payload: bytes) -> bytes:
    return struct.pack(">I", 8 + len(payload)) + kind + payload


def _data(kind: int, value: bytes) -> bytes:
    return _atom(b"data", struct.pack(">II", kind, 0) + value)


def m4a(tags: dict[bytes, str], track: tuple[int, int] | None = None, cover: bytes | None = None) -> bytes:
    """An MP4 audio file: `moov/mvhd` (2 s) and `moov/udta/meta/ilst` with `tags` (b"\\xa9nam", b"\\xa9ART"...)."""
    items = b"".join(_atom(kind, _data(1, text.encode())) for kind, text in tags.items())
    if track:
        items += _atom(b"trkn", _data(0, struct.pack(">HHHH", 0, track[0], track[1], 0)))
    if cover is not None:
        items += _atom(b"covr", _data(14 if cover.startswith(b"\x89PNG") else 13, cover))
    hdlr = _atom(b"hdlr", b"\x00" * 8 + b"mdirappl" + b"\x00" * 9)
    meta = _atom(b"meta", b"\x00\x00\x00\x00" + hdlr + _atom(b"ilst", items))
    mvhd = _atom(b"mvhd", b"\x00" * 12 + struct.pack(">II", 1000, 2000) + b"\x00" * 80)
    ftyp = _atom(b"ftyp", b"M4A \x00\x00\x00\x00M4A isom")
    return ftyp + _atom(b"moov", mvhd + _atom(b"udta", meta)) + _atom(b"mdat", b"\x00" * 64)


def checksum(data: bytes) -> int:
    """For assertions on covers: the CRC-32 of the bytes."""
    return zlib.crc32(data)
