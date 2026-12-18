"""Local cliphist operations. Only IDs cross the command line."""

import base64
import hashlib
import json
import os
import re
import sqlite3
import subprocess
import sys
from pathlib import Path
from urllib.parse import unquote, urlsplit

IMAGE = re.compile(
    r"^\[\[ (?:binary data|image) (.+?) (jpe?g|png|bmp|webp|gif) (\d+x\d+) \]\]$"
)
COLOR = re.compile(r"#[0-9a-fA-F]{3}(?:[0-9a-fA-F]{3})?")
SHELL = re.compile(
    r"^(?:\$ |#!.*/(?:ba)?sh|(?:sudo|git|nix|nixos-rebuild|home-manager|nh|curl|wget|ssh|cd|ls|cat|cp|mv|rm|echo|rg|grep|find|chmod|pip|npm|pnpm|bun|node|cargo|go|docker|podman|systemctl|journalctl|hyprctl|qs|python3?|bash|fish|zsh|make|ffmpeg)\s)"
)
NIX = re.compile(
    r"(?:\b(?:pkgs|lib|inputs|config|services|programs|environment)\.|\b(?:with pkgs|builtins\.|mkIf\b)|^\{\s*\w[\w.]*\s*=)"
)
CODE = re.compile(
    r"^(?:import |from \w+ import |def |async |class |function |const |let |var |fn |pub |#include |(?:SELECT|INSERT|UPDATE)\s|<\w+[ >]|\w+\s*=\s*\S|[\w.]+\(.*\))"
)


def clip(*args, data=None):
    return subprocess.run(
        ["cliphist", *args], input=data, stdout=subprocess.PIPE, check=True
    ).stdout


def describe(preview):
    text = preview.strip()
    image = IMAGE.fullmatch(text)
    if image:
        size, fmt, dims = image.groups()
        return "Images", f"{fmt.upper()}  ·  {dims}", f"{dims}  ·  {size}", fmt
    if COLOR.fullmatch(text):
        return "Colors", "Hex colour", text, ""
    if re.fullmatch(r"https?://[^\s]+", text, re.IGNORECASE):
        try:
            host = urlsplit(text).hostname
            if host:
                return "Links", host, text, ""
        except ValueError:
            pass
    if text.startswith(("/", "~/", "file:///")):
        return "Files", "File path", text, ""
    if SHELL.search(text):
        return "Code", "Shell", text, ""
    if re.match(r'^(?:\{\s*"|\[\s*["{\d\[]|\{\}|\[\])', text):
        return "Code", "JSON", text, ""
    if NIX.search(text):
        return "Code", "Nix", text, ""
    if CODE.search(text):
        return "Code", "Code", text, ""
    return "Text", "Text", text, ""


def entry(key, preview, pin=""):
    category, label, display, fmt = describe(preview)
    return {
        "id": key,
        "pin": pin,
        "category": category,
        "label": label,
        "preview": display,
        "isImage": bool(fmt),
        "imageType": fmt,
    }


def database():
    state = (
        Path(os.getenv("XDG_STATE_HOME") or Path.home() / ".local/state") / "quickshell"
    )
    state.mkdir(parents=True, exist_ok=True)
    db = sqlite3.connect(state / "clipboard-pins.sqlite")
    db.execute("PRAGMA secure_delete = ON")
    db.execute(
        "CREATE TABLE IF NOT EXISTS pins (key TEXT PRIMARY KEY, source TEXT, preview TEXT, data BLOB)"
    )
    return db


def history():
    for line in clip("list").decode(errors="replace").split("\n"):
        key, sep, preview = line.partition("\t")
        if sep and key.isdecimal():
            yield key, preview


def decode(db, key):
    if key.isdecimal():
        return clip("decode", key)
    return db.execute("SELECT data FROM pins WHERE key=?", (key,)).fetchone()[0]


def open_item(text):
    text = text.strip()
    kind = describe(text)[0]
    if kind == "Links":
        subprocess.run(["xdg-open", text], check=True, stdout=subprocess.DEVNULL)
    elif kind == "Files":
        path = Path(
            unquote(text[7:]) if text.startswith("file:///") else text
        ).expanduser()
        if not path.is_absolute() or not path.exists():
            raise ValueError("Path unavailable")
        result = subprocess.run(
            [
                "gdbus",
                "call",
                "--session",
                "--dest",
                "org.freedesktop.FileManager1",
                "--object-path",
                "/org/freedesktop/FileManager1",
                "--method",
                "org.freedesktop.FileManager1.ShowItems",
                json.dumps([path.as_uri()]),
                "",
            ],
            check=False,
            stdout=subprocess.DEVNULL,
        )
        if result.returncode:
            subprocess.run(
                ["xdg-open", str(path if path.is_dir() else path.parent)],
                check=True,
                stdout=subprocess.DEVNULL,
            )
    else:
        raise ValueError("Invalid target")


def run(action, key="", fmt=""):
    os.umask(0o077)
    db = database()
    if action == "list":
        saved = db.execute(
            "SELECT key, source, preview FROM pins ORDER BY rowid DESC"
        ).fetchall()
        pins = {(src, preview): k for k, src, preview in saved}
        return {
            "history": [entry(k, p, pins.get((k, p), "")) for k, p in history()],
            "pins": [entry(k, p, k) for k, _, p in saved],
        }
    if action == "wipe":
        clip("wipe")
        with db:
            db.execute("UPDATE pins SET source=NULL")
    elif action == "delete" and key.isdecimal():
        clip("delete", data=key.encode())
        with db:
            db.execute("UPDATE pins SET source=NULL WHERE source=?", (key,))
    elif action == "unpin":
        with db:
            db.execute("DELETE FROM pins WHERE key=?", (key,))
    elif action == "pin" and key.isdecimal():
        preview = dict(history())[key]
        data = decode(db, key)
        digest = "p" + hashlib.sha256(data).hexdigest()
        with db:
            db.execute(
                "INSERT OR REPLACE INTO pins VALUES(?,?,?,?)",
                (digest, key, preview, data),
            )
    else:
        data = decode(db, key)
        if not data:
            raise ValueError("Empty entry")
        if action in ("copy", "plain"):
            args = ["wl-copy"]
            if action == "plain":
                args += ["--type", "text/plain;charset=utf-8"]
            elif fmt:
                args += ["--type", "image/" + ("jpeg" if fmt == "jpg" else fmt)]
            subprocess.run(
                args,
                input=data,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                check=True,
            )
        elif action == "open":
            open_item(data.decode())
        elif action in ("thumb", "preview") and fmt in (
            "jpeg",
            "jpg",
            "png",
            "webp",
            "bmp",
            "gif",
        ):
            size = "340x240>" if action == "thumb" else "1600x1600>"
            image = subprocess.run(
                ["magick", fmt + ":-[0]", "-thumbnail", size, "png:-"],
                input=data,
                stdout=subprocess.PIPE,
                check=True,
                timeout=12,
            ).stdout
            return "data:image/png;base64," + base64.b64encode(image).decode()
        elif action == "preview":
            text = data[:80004].decode(errors="replace")
            return {"text": text[:20000], "truncated": len(text) > 20000}
        else:
            raise ValueError("Unknown action")
    return True


if __name__ == "__main__":
    try:
        print(json.dumps(run(*sys.argv[1:])))
    except (
        OSError,
        ValueError,
        KeyError,
        TypeError,
        sqlite3.Error,
        subprocess.SubprocessError,
    ):
        sys.exit(1)
