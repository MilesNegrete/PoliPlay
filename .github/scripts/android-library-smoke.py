"""Verify that Android's directory picker grants lasting access to library files."""

import hashlib
import json
import os
import re
import struct
import subprocess
import time
import xml.etree.ElementTree as ET
import zipfile
import zlib
from pathlib import Path


PACKAGE = "com.example.poliplay"
FOLDER = "/sdcard/Documents/PoliPlayTest"
TITLE = "PoliPlay Fixture Book"
PHOTO = "nested-photo.png"
EVIDENCE = Path(os.environ["EVIDENCE"])


def adb(*args, check=True):
    return subprocess.run(
        ["adb", *args], capture_output=True, check=check, timeout=30
    )


def shell(*args, check=True):
    return adb("shell", *args, check=check)


def make_fixtures():
    book = EVIDENCE / "fixture.epub"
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
            f'<dc:title>{TITLE}</dc:title><dc:identifier id="fixture">urn:poliplay:fixture</dc:identifier>'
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
    adb("push", str(book), f"{FOLDER}/fixture.epub")
    adb("push", str(photo), f"{FOLDER}/nested/{PHOTO}")
    (EVIDENCE / "fixtures-on-device.txt").write_bytes(shell("ls", "-lR", FOLDER).stdout)


def screen():
    result = shell(
        "uiautomator dump /data/local/tmp/poliplay-window.xml >/dev/null && cat /data/local/tmp/poliplay-window.xml",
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


def diagnose():
    make_fixtures()
    shell("logcat", "-c")
    shell("am", "start", "-W", "-n", f"{PACKAGE}/.MainActivity")
    tap_label("Library", "My library")
    tap_label("More options")
    tap_label("Scan folder for all media")
    picker_start = {"documents", "show roots", "open from", "show navigation drawer"}
    entry = wait_for("Documents folder or storage menu", picker_start.__contains__)
    tap(entry)
    if not any(label.casefold() == "documents" for label in labels(entry)):
        tap(wait_for("internal shared storage", lambda label: (
            label in {"internal storage", "internal shared storage", "poliplay emulator"}
            or label.startswith(("sdk_gphone", "sdk phone", "pixel", "android sdk built for"))
        )))
        tap_label("Documents")
    tap_label("PoliPlayTest")
    save_screen("01-selected-folder")
    tap_label("Use this folder")
    tap_label("Allow")

    scan_error = wait_for(
        "folder scan result",
        lambda label: (
            label.startswith(("could not scan this folder", "could not open the folder picker"))
            or label in {"1 book found", "no media found"}
        ),
    )
    result = next(label for label in labels(scan_error) if label)
    (EVIDENCE / "scan-result.xml").write_bytes((EVIDENCE / "latest-window.xml").read_bytes())
    save_screen("02-scan-result")
    details = capture_storage_access()
    snapshot = shell("run-as", PACKAGE, "cat", "files/poliplay/library.json", check=False)
    if snapshot.returncode == 0:
        (EVIDENCE / "library.json").write_bytes(snapshot.stdout)

    if result.casefold().splitlines()[0] != "1 book found":
        raise RuntimeError(f"Folder scan failed: {result}. App UID filesystem check: {details}")
    library = json.loads(snapshot.stdout)
    assert library["folderPath"].startswith("content://"), library
    assert [(book["title"], book["path"].startswith("content://")) for book in library["books"]] == [
        (TITLE, True)
    ], library
    assert [(photo["name"], photo["path"].startswith("content://")) for photo in library["photos"]] == [
        (PHOTO, True)
    ], library

    shell("am", "force-stop", PACKAGE)
    shell("am", "start", "-W", "-n", f"{PACKAGE}/.MainActivity")
    tap_label("Library", "My library")
    tap_label(TITLE)
    tap_label("Table of contents")
    wait_for("chapter in the opened EPUB", lambda label: label == "fixture chapter")
    save_screen("03-opened-book-after-restart")
    shell("input", "keyevent", "4")
    shell("input", "keyevent", "4")
    shell("input", "swipe", "350", "1030", "350", "370", "300")
    tap_label(PHOTO)
    wait_for("photo viewer", lambda label: label == "back")
    save_screen("04-opened-photo-after-restart")
    photo_digest = hashlib.sha256((EVIDENCE / PHOTO).read_bytes()).hexdigest()
    cached = shell(f"run-as {PACKAGE} sh -c 'sha256sum cache/library-documents/*'").stdout.decode()
    assert photo_digest in cached, "The expected photo was not read into the app cache."
    result = "Scanned one EPUB and one nested PNG and opened both after restarting."

    note = f"Android 16 folder scan: {result}"
    if details:
        note += f" App UID filesystem check: {details.splitlines()[0]}"
    print(f"::notice title=Folder scan result::{note}", flush=True)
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
