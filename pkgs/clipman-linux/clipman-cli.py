#!/usr/bin/env python3
"""Headless helper for Clipman Server history, driving clipman-gui-backend.

  clipman-cli pick    show history in wofi, copy the chosen entry
  clipman-cli store   run from `wl-paste --watch`: add the current clipboard
                      (text, or a PNG/JPEG image) to history
  clipman-cli list    print history as JSON

Requires a profile created once in the Clipman GUI with
"Remember on this device" ticked, so no password prompt is needed.
"""

import base64
import binascii
import json
import os
import re
import subprocess
import sys

BACKEND = os.environ.get("CLIPMAN_GUI_BACKEND", "clipman-gui-backend")
MAX_STORE_BYTES = 1024 * 1024
# Same limits/format as the Clipman GUI: the backend's prepare_image shrinks
# the image and wraps it in an <img data-clipman-image> rich-text entry.
IMAGE_MIME_TYPES = ("image/png", "image/jpeg")
MAX_IMAGE_INPUT_BYTES = 16 * 1024 * 1024
CLIPMAN_IMAGE = re.compile(
    r'^<img data-clipman-image="1" data-clipman-filename="[^"<>]*" alt="[^"<>]*" '
    r'src="data:(image/(?:jpeg|png));base64,([A-Za-z0-9+/]*={0,2})">$'
)


class BackendError(Exception):
    pass


class Backend:
    def __init__(self):
        self.proc = subprocess.Popen(
            [BACKEND], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL, text=True, encoding="utf-8", bufsize=1,
        )
        self.next_id = 1
        ready = self._read(0)
        if not ready.get("ok"):
            raise BackendError(ready.get("error", "backend failed to start"))
        state = ready.get("result", {})
        if not state.get("configured"):
            raise BackendError("Clipman is not set up. Open the Clipman app once and connect to the server.")
        if state.get("needs_password"):
            raise BackendError("History password not remembered. Unlock in the Clipman app with \"Remember on this device\".")

    def _read(self, want_id):
        for line in self.proc.stdout:
            try:
                msg = json.loads(line)
            except ValueError:
                continue
            if msg.get("id", 0) == want_id:
                return msg
        raise BackendError("backend exited unexpectedly")

    def call(self, action, params=None):
        request_id = self.next_id
        self.next_id += 1
        self.proc.stdin.write(json.dumps({"id": request_id, "action": action, "params": params or {}}) + "\n")
        self.proc.stdin.flush()
        msg = self._read(request_id)
        if not msg.get("ok"):
            raise BackendError(msg.get("error", f"{action} failed"))
        return msg.get("result", {})

    def close(self):
        try:
            self.call("shutdown")
        except (BackendError, OSError):
            pass
        try:
            self.proc.wait(timeout=5)
        except subprocess.TimeoutExpired:
            self.proc.kill()


def history(backend):
    result = backend.call("refresh", {"force": True})
    result = result.get("history", result)
    entries = [e for e in result.get("entries", []) if not e.get("deleted_unix_ms")]
    pinned = [e for e in entries if e.get("pinned")]
    normal = [e for e in entries if not e.get("pinned")]
    pinned.sort(key=lambda e: e.get("manual_order", 0))
    normal.sort(key=lambda e: e.get("last_used_unix_ms", 0), reverse=True)
    return pinned + normal


def entry_image(entry):
    """Return (mime, bytes) if the entry is a Clipman image, else None."""
    rich = entry.get("rich_text")
    if not isinstance(rich, dict):
        return None
    match = CLIPMAN_IMAGE.fullmatch(str(rich.get("html_fragment") or ""))
    if not match:
        return None
    try:
        data = base64.b64decode(match.group(2), validate=True)
    except (binascii.Error, ValueError):
        return None
    return (match.group(1), data) if data else None


def label(entry, limit=200):
    text = " ".join(str(entry.get("text", "")).split())
    if entry_image(entry):
        text = "🖼 " + text
    name = str(entry.get("name", "")).strip()
    if name:
        text = f"{name}: {text}"
    if len(text) > limit:
        text = text[: limit - 1] + "…"
    return ("📌 " if entry.get("pinned") else "") + (text or "(empty)")


def notify(message):
    print(message, file=sys.stderr)
    try:
        subprocess.run(["notify-send", "-a", "Clipman", "Clipman", message], check=False, timeout=5)
    except (OSError, subprocess.SubprocessError):
        pass


def cmd_pick(backend):
    entries = history(backend)
    if not entries:
        notify("Clipboard history is empty.")
        return 0
    menu = "\n".join(f"{i}\t{label(e)}" for i, e in enumerate(entries))
    chosen = subprocess.run(
        ["wofi", "--dmenu", "--insensitive", "--prompt", "Clipboard"],
        input=menu, capture_output=True, text=True, check=False,
    ).stdout.strip()
    if not chosen:
        return 0
    try:
        entry = entries[int(chosen.split("\t", 1)[0])]
    except (ValueError, IndexError):
        return 1
    image = entry_image(entry)
    if image:
        mime, data = image
        subprocess.run(["wl-copy", "--type", mime], input=data, check=True)
    else:
        text = entry.get("text", "")
        if entry.get("is_template"):
            text = backend.call("resolve_template", {"id": entry["id"]}).get("text", text)
        subprocess.run(["wl-copy", "--", text], check=True)
    backend.call("touch", {"id": entry["id"]})
    return 0


def clipboard_types():
    result = subprocess.run(["wl-paste", "--list-types"], capture_output=True, text=True, check=False)
    return [line.strip() for line in result.stdout.splitlines() if line.strip()]


def read_clipboard(mime, limit):
    """Read the clipboard as `mime`; None if empty or larger than `limit`."""
    proc = subprocess.Popen(["wl-paste", "--no-newline", "--type", mime], stdout=subprocess.PIPE)
    data = proc.stdout.read(limit + 1)
    proc.stdout.close()
    proc.wait()
    return data if data and len(data) <= limit else None


def store_choice():
    """Decide what the current clipboard holds: ("text", None), ("image", mime) or None."""
    types = clipboard_types()
    # Anything offering plain text (incl. office apps that also offer a
    # rendered bitmap) is stored as text; image-only selections as images.
    if any(t == "text/plain" or t.startswith("text/plain;") or t in ("UTF8_STRING", "STRING", "TEXT") for t in types):
        return ("text", None)
    image_mime = next((m for m in IMAGE_MIME_TYPES if m in types), None)
    return ("image", image_mime) if image_mime else None


def store_image(backend, mime):
    data = read_clipboard(mime, MAX_IMAGE_INPUT_BYTES)
    if not data:
        return 0
    filename = "Clipboard image.png" if mime == "image/png" else "Clipboard image.jpg"
    prepared = backend.call("prepare_image", {
        "mime": mime, "filename": filename, "data_base64": base64.b64encode(data).decode("ascii"),
    })
    backend.call("put", {
        "text": prepared.get("text", ""), "group": "", "duplicate": "move",
        "rich_text": prepared.get("rich_text"),
    })
    return 0


def cmd_store(backend):
    choice = store_choice()
    if not choice:
        return 0
    if choice[0] == "image":
        return store_image(backend, choice[1])
    data = read_clipboard("text/plain;charset=utf-8", MAX_STORE_BYTES) or read_clipboard("text", MAX_STORE_BYTES)
    if not data:
        return 0
    try:
        text = data.decode("utf-8")
    except UnicodeDecodeError:
        return 0
    if not text.strip():
        return 0
    backend.call("put", {"text": text, "group": "", "duplicate": "move", "rich_text": None})
    return 0


def cmd_list(backend):
    json.dump(history(backend), sys.stdout, ensure_ascii=False, indent=2)
    print()
    return 0


def main():
    commands = {"pick": cmd_pick, "store": cmd_store, "list": cmd_list}
    if len(sys.argv) != 2 or sys.argv[1] not in commands:
        print(__doc__.strip(), file=sys.stderr)
        return 2
    # wl-paste --watch exports CLIPBOARD_STATE; skip secrets marked sensitive
    # (e.g. KeePassXC / Bitwarden set x-kde-passwordManagerHint).
    if sys.argv[1] == "store":
        # The watcher pipes the selection in some type; we re-read it with
        # an explicit type, so just drain stdin to keep wl-paste happy.
        try:
            while sys.stdin.buffer.read(1024 * 1024):
                pass
        except OSError:
            pass
        if os.environ.get("CLIPBOARD_STATE") in ("sensitive", "nil", "clear"):
            return 0
    try:
        backend = Backend()
    except (BackendError, OSError) as error:
        if sys.argv[1] == "store":
            print(error, file=sys.stderr)
        else:
            notify(str(error))
        return 1
    try:
        return commands[sys.argv[1]](backend)
    except BackendError as error:
        notify(str(error)) if sys.argv[1] == "pick" else print(error, file=sys.stderr)
        return 1
    finally:
        backend.close()


if __name__ == "__main__":
    sys.exit(main())
