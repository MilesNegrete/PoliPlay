"""Verify that Android's directory picker grants lasting access to library files."""

import hashlib
import json
import os
import re
import struct
import subprocess
import time
import wave
import xml.etree.ElementTree as ET
import zipfile
import zlib
from pathlib import Path


PACKAGE = "com.example.poliplay"
FOLDER = "/sdcard/Documents/PoliPlayTest"
OTHER_FOLDER = "/sdcard/Documents/PoliPlayOther"
TITLE = "PoliPlay Fixture Book"
OTHER_TITLE = "PoliPlay Nested Book"
PHOTO = "nested-photo.png"
TRACK = "fixture-tone.wav"
EVIDENCE = Path(os.environ["EVIDENCE"])


def adb(*args, check=True):
    return subprocess.run(
        ["adb", *args], capture_output=True, check=check, timeout=30
    )


def shell(*args, check=True):
    return adb("shell", *args, check=check)


def make_book(book, title):
    with zipfile.ZipFile(book, "w") as epub:
        epub.writestr("mimetype", "application/epub+zip")
        epub.writestr(
            "META-INF/container.xml",
            '<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">'
            '<rootfiles><rootfile full-path="package.opf" '
            'media-type="application/oebps-package+xml"/></rootfiles></container>',
        )
        epub.writestr(
            "package.opf",
            '<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="fixture">'
            '<metadata xmlns:dc="http://purl.org/dc/elements/1.1/">'
            f'<dc:title>{title}</dc:title><dc:identifier id="fixture">urn:poliplay:{book.stem}</dc:identifier>'
            '<dc:language>en</dc:language><meta property="dcterms:modified">2026-01-01T00:00:00Z</meta>'
            '</metadata><manifest><item id="chapter" href="chapter.xhtml" media-type="application/xhtml+xml"/>'
            '<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>'
            '</manifest><spine><itemref idref="chapter"/></spine></package>',
        )
        epub.writestr(
            "nav.xhtml",
            '<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">'
            '<head><title>Contents</title></head><body><nav epub:type="toc"><ol><li>'
            '<a href="chapter.xhtml">Fixture chapter</a></li></ol></nav></body></html>',
        )
        epub.writestr(
            "chapter.xhtml",
            '<html xmlns="http://www.w3.org/1999/xhtml"><head><title>Fixture chapter</title></head>'
            '<body><p>PoliPlay emulator fixture chapter.</p></body></html>',
        )


def make_fixtures():
    book = EVIDENCE / "fixture.epub"
    nested_book = EVIDENCE / "nested.EPUB"
    make_book(book, TITLE)
    make_book(nested_book, OTHER_TITLE)

    def png_chunk(kind, data):
        payload = kind + data
        return struct.pack(">I", len(data)) + payload + struct.pack(">I", zlib.crc32(payload))

    photo = EVIDENCE / PHOTO
    photo.write_bytes(
        b"\x89PNG\r\n\x1a\n"
        + png_chunk(b"IHDR", struct.pack(">IIBBBBB", 16, 16, 8, 2, 0, 0, 0))
        + png_chunk(b"IDAT", zlib.compress((b"\x00" + b"\x24\x82\x70" * 16) * 16))
        + png_chunk(b"IEND", b"")
    )
    shell("mkdir", "-p", f"{FOLDER}/nested")
    shell("mkdir", "-p", f"{OTHER_FOLDER}/nested")
    adb("push", str(book), f"{FOLDER}/fixture.epub")
    adb("push", str(photo), f"{FOLDER}/nested/{PHOTO}")
    adb("push", str(nested_book), f"{OTHER_FOLDER}/nested/nested.EPUB")
    tone = EVIDENCE / TRACK
    with wave.open(str(tone), "wb") as wav:
        wav.setparams((1, 2, 8000, 0, "NONE", "not compressed"))
        cycle = struct.pack("<20h", *([300] * 10 + [-300] * 10))
        wav.writeframes(cycle * 48000)
    adb("push", str(tone), f"{OTHER_FOLDER}/{TRACK}")
    (EVIDENCE / "fixtures-on-device.txt").write_bytes(shell("ls", "-lR", FOLDER, OTHER_FOLDER).stdout)


def screen():
    result = shell(
        "window=/data/local/tmp/poliplay-window.xml; : > \"$window\"; "
        "uiautomator dump \"$window\" >/dev/null && cat \"$window\"",
        check=False,
    )
    if result.returncode != 0:
        return []
    (EVIDENCE / "latest-window.xml").write_bytes(result.stdout)
    try:
        return list(ET.fromstring(result.stdout).iter("node"))
    except ET.ParseError:
        return []


def labels(node):
    return (node.get("text", ""), node.get("content-desc", ""))


def wait_for(description, predicate, seconds=35, require_enabled=False):
    until = time.monotonic() + seconds
    while time.monotonic() < until:
        nodes = screen()
        for node in nodes:
            if require_enabled and node.get("enabled") == "false":
                continue
            if any(predicate(label.strip().casefold()) for label in labels(node)):
                return node
        time.sleep(0.3)
    choices = [label for node in nodes for label in labels(node) if label]
    raise RuntimeError(f"Could not find {description}. Visible labels: {choices}")


def tap(node):
    left, top, right, bottom = map(int, re.findall(r"\d+", node.get("bounds", "")))
    shell("input", "tap", str((left + right) // 2), str((top + bottom) // 2))


def tap_label(*names):
    expected = {name.casefold() for name in names}
    tap(wait_for(" / ".join(names), lambda label: label.split("\n", 1)[0] in expected,
                 require_enabled=True))


def save_screen(name):
    (EVIDENCE / f"{name}.png").write_bytes(adb("exec-out", "screencap", "-p").stdout)
    screen()
    source = EVIDENCE / "latest-window.xml"
    if source.exists():
        (EVIDENCE / f"{name}.xml").write_bytes(source.read_bytes())


def capture_storage_access():
    result = shell("run-as", PACKAGE, "ls", "-lR", FOLDER, check=False)
    details = (result.stdout + result.stderr).decode(errors="replace").strip()
    (EVIDENCE / "app-uid-storage-access.txt").write_text(f"Exit code {result.returncode}\n{details}\n")
    grants = shell("dumpsys", "uri_grants", check=False).stdout.decode(errors="replace")
    (EVIDENCE / "uri-grants.txt").write_text(grants)
    return details


def choose_folder(name, fresh=True):
    tap_label("More options")
    tap_label("Scan folder for all media")
    picker_start = {name.casefold(), "documents", "show roots", "open from", "show navigation drawer"}
    entry = wait_for("folder or storage menu", picker_start.__contains__)
    entry_label = next(label.strip().casefold() for label in labels(entry) if label.strip().casefold() in picker_start)
    if entry_label not in {"documents", name.casefold()}:
        tap(entry)
        tap(wait_for("internal shared storage", lambda label: (
            label in {"internal storage", "internal shared storage", "poliplay emulator"}
            or label.startswith(("sdk_gphone", "sdk phone", "pixel", "android sdk built for"))
        )))
        tap_label("Documents")
    elif entry_label == "documents":
        tap(entry)
    tap_label(name)
    tap_label("Use this folder")
    if fresh:
        tap_label("Allow")
        return
    confirm = wait_for("folder confirmation or return to the library",
                       lambda label: label in {"allow", "your media library"}, require_enabled=True)
    if any(label.casefold() == "allow" for label in labels(confirm)):
        tap(confirm)


def wait_for_library(expected_titles, previous_inode=None):
    deadline = time.monotonic() + 30
    while time.monotonic() < deadline:
        snapshot = shell("run-as", PACKAGE, "cat", "files/poliplay/library.json", check=False)
        if snapshot.returncode == 0:
            library = json.loads(snapshot.stdout)
            folders = library["folders"]
            books = [book for folder in folders for book in folder["books"]]
            if (sorted(book["title"] for book in books) == sorted(expected_titles)
                    and (previous_inode is None or library_inode() != previous_inode)):
                assert all(book["path"].startswith("content://") for book in books), library
                return library
        time.sleep(1)
    visible = [label for node in screen() for label in labels(node) if label]
    raise RuntimeError(
        f"Library did not contain {expected_titles}. Last index: {snapshot.stdout!r}. "
        f"Visible labels: {visible}"
    )


def library_inode():
    return shell("run-as", PACKAGE, "stat", "-c", "%i", "files/poliplay/library.json").stdout.strip()


def open_book(title):
    tap_label(title)
    tap_label("Table of contents")
    wait_for("chapter in the opened EPUB", lambda label: label == "fixture chapter")
    shell("input", "keyevent", "4")
    shell("input", "keyevent", "4")


def wait_for_media_state(expected):
    deadline = time.monotonic() + 20
    while time.monotonic() < deadline:
        dump = shell("dumpsys", "media_session").stdout.decode(errors="replace")
        (EVIDENCE / "media-session.txt").write_text(dump)
        match = re.search(
            rf"package={re.escape(PACKAGE)}\b.*?state=PlaybackState \{{state=(?:[A-Z_]+\()?(\d+)\)?, position=(-?\d+)",
            dump, re.DOTALL,
        )
        if match and int(match[1]) in expected:
            return int(match[2])
        if not match and None in expected:
            return 0
        time.sleep(0.5)
    states = [line.strip() for line in dump.splitlines() if "state=PlaybackState" in line]
    raise RuntimeError(f"Android media session did not reach {expected}. Last states: {states}")


def test_music():
    shell("input", "swipe", "350", "1080", "350", "310", "350")
    shell("input", "swipe", "350", "1080", "350", "310", "350")
    tap_label(TRACK)
    wait_for_media_state({3})  # Android PlaybackState.STATE_PLAYING
    tap_label("Pause")
    foreground_position = wait_for_media_state({2})
    tap_label("Play")
    wait_for_media_state({3})
    shell("am", "start", "-W", "-a", "android.settings.SETTINGS")
    time.sleep(4)
    wait_for_media_state({3})
    shell("cmd", "media_session", "dispatch", "pause")
    background_position = wait_for_media_state({2})
    assert background_position >= foreground_position + 2000, (foreground_position, background_position)
    shell("cmd", "media_session", "dispatch", "play")
    wait_for_media_state({3})
    shell("input", "keyevent", "223")  # KEYCODE_SLEEP
    time.sleep(4)
    power = shell("dumpsys", "power").stdout.decode(errors="replace")
    (EVIDENCE / "screen-off.txt").write_text(power)
    assert re.search(r"mWakefulness=(?:Asleep|Dozing)", power), "Emulator screen did not turn off."
    wait_for_media_state({3})
    shell("cmd", "media_session", "dispatch", "pause")
    screen_off_position = wait_for_media_state({2})
    assert screen_off_position >= background_position + 2000, (background_position, screen_off_position)

    shell("input", "keyevent", "224")  # KEYCODE_WAKEUP
    shell("input", "keyevent", "82")
    shell("cmd", "statusbar", "expand-notifications")
    is_play = lambda label: label in {"play", "resume"} or label.startswith(("play ", "resume "))
    try:
        play_button = wait_for("notification Play control", is_play, seconds=12)
    except RuntimeError:
        shell("cmd", "statusbar", "expand-settings")
        play_button = wait_for("system media Play control", is_play)
    tap(play_button)
    wait_for_media_state({3})
    shell("cmd", "statusbar", "collapse")
    shell("am", "start", "-W", "-n", f"{PACKAGE}/.MainActivity")
    tap_label("Stop")
    wait_for_media_state({None, 0, 1})
    return foreground_position, background_position, screen_off_position


def diagnose():
    make_fixtures()
    shell("logcat", "-c")
    shell("am", "start", "-W", "-n", f"{PACKAGE}/.MainActivity")
    tap_label("Library", "My library")
    choose_folder("PoliPlayTest")
    wait_for_library([TITLE])
    choose_folder("PoliPlayOther")
    library = wait_for_library([TITLE, OTHER_TITLE])
    assert len(library["folders"]) == 2, library
    assert [photo["name"] for folder in library["folders"] for photo in folder["photos"]] == [PHOTO]
    assert [track["name"] for folder in library["folders"] for track in folder["mediaFiles"]] == [TRACK]
    previous_inode = library_inode()
    choose_folder("PoliPlayOther", fresh=False)
    assert len(wait_for_library([TITLE, OTHER_TITLE], previous_inode)["folders"]) == 2
    save_screen("01-two-folders")
    capture_storage_access()
    (EVIDENCE / "library.json").write_text(json.dumps(library, indent=2))

    shell("am", "force-stop", PACKAGE)
    shell("am", "start", "-W", "-n", f"{PACKAGE}/.MainActivity")
    tap_label("Library", "My library")
    open_book(TITLE)
    open_book(OTHER_TITLE)
    shell("input", "swipe", "350", "1030", "350", "370", "300")
    tap_label(PHOTO)
    wait_for("photo viewer", lambda label: label == "back")
    save_screen("04-opened-photo-after-restart")
    photo_digest = hashlib.sha256((EVIDENCE / PHOTO).read_bytes()).hexdigest()
    cached = shell(f"run-as {PACKAGE} sh -c 'sha256sum cache/library-documents/*'").stdout.decode()
    assert photo_digest in cached, "The expected photo was not read into the app cache."
    shell("input", "keyevent", "4")
    positions = test_music()
    note = (
        "Android 16: two folders survived a rescan and restart, both EPUBs and the PNG opened, "
        f"and playback advanced with another app open and with the screen off (paused positions: {positions} ms). "
        "Notification Play and in-app Stop worked."
    )
    print(f"::notice title=Android library and playback::{note}", flush=True)
    with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as summary:
        summary.write(f"\n{note}\n")


if __name__ == "__main__":
    try:
        diagnose()
    except Exception as error:
        print(f"::error title=Android diagnostic::{error}", flush=True)
        save_screen("diagnostic-failure")
        raise
    finally:
        (EVIDENCE / "picker-logcat.txt").write_bytes(
            shell(
                "logcat", "-d", "-t", "1500", "-s", "FilePickerDelegate", "FileUtils",
                "flutter", "AndroidRuntime", check=False,
            ).stdout
        )
