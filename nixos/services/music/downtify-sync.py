"""Point Downtify at the library and follow every artist in it.

Run by downtify-sync.service (see downtify.nix):
    downtify-sync.py BASE_URL LIBRARY_DIR PASSWORD_FILE

1. Signs in as admin. On the first run that is the default admin/downtify;
   the password is then replaced by a random one saved in PASSWORD_FILE.
2. Applies the settings below and indexes LIBRARY_DIR as an existing music
   folder, so songs already there are linked rather than downloaded again.
3. For every artist folder in LIBRARY_DIR that isn't followed yet, looks the
   name up on YouTube Music and follows the artist when exactly one artist
   has that name. Ambiguous names are only logged; follow those in the web UI.
"""

import http.cookiejar
import json
import os
import secrets
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

BASE, LIBRARY, PASSWORD_FILE = sys.argv[1:4]
DEFAULT_PASSWORD = "downtify"
INTERVAL_MINUTES = 24 * 60

SETTINGS = {
    # Keep YouTube's own Opus/AAC instead of re-encoding it.
    "format": "original",
    "audio_providers": ["youtube-music", "youtube", "soundcloud"],
    # Link songs the library already has.
    "overwrite_existing_files": False,
    "organize_by_artist": True,
    "organize_by_album": True,
    "max_parallel_downloads": 2,
    "download_delay_seconds": 3,
}

opener = urllib.request.build_opener(
    urllib.request.HTTPCookieProcessor(http.cookiejar.CookieJar())
)


def call(method, path, body=None, query=None):
    url = BASE + path
    if query:
        url += "?" + urllib.parse.urlencode(query)
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(url, data=data, method=method)
    if data is not None:
        req.add_header("Content-Type", "application/json")
    try:
        with opener.open(req, timeout=120) as resp:
            raw = resp.read()
            return resp.status, json.loads(raw) if raw else None
    except urllib.error.HTTPError as e:
        raw = e.read()
        try:
            payload = json.loads(raw)
        except ValueError:
            payload = raw.decode(errors="replace")
        return e.code, payload


def wait_until_up():
    for _ in range(60):
        try:
            if call("GET", "/api/health")[0] == 200:
                return
        except OSError:
            pass
        time.sleep(5)
    sys.exit("Downtify didn't come up")


def read(path):
    try:
        with open(path) as f:
            return f.read().strip()
    except FileNotFoundError:
        return None


def write_private(path, text):
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as f:
        f.write(text + "\n")


def login(password):
    status, _ = call("POST", "/api/auth/login", {"username": "admin", "password": password})
    return status == 200


def sign_in():
    saved = read(PASSWORD_FILE)
    if saved and login(saved):
        return
    # A run that died between changing the password and saving it leaves it
    # in the .new file.
    pending = PASSWORD_FILE + ".new"
    if read(pending) and login(read(pending)):
        os.replace(pending, PASSWORD_FILE)
        return
    if not login(DEFAULT_PASSWORD):
        sys.exit(f"can't sign in to Downtify as admin; check {PASSWORD_FILE}")
    new = secrets.token_urlsafe(18)
    write_private(pending, new)
    status, body = call(
        "PUT",
        "/api/me/password",
        {"current_password": DEFAULT_PASSWORD, "new_password": new},
    )
    if status != 200:
        sys.exit(f"changing the default password failed: {status} {body}")
    os.replace(pending, PASSWORD_FILE)
    print(f"admin password set, saved in {PASSWORD_FILE}")


def index_library():
    status, body = call("POST", "/api/library/external/sync", {"folders": [LIBRARY]})
    if status not in (200, 202, 409):
        sys.exit(f"indexing {LIBRARY} failed: {status} {body}")
    # Wait, so new watches already see what the library has.
    for _ in range(360):
        status, body = call("GET", "/api/library/external/sync")
        if status == 200 and body.get("state") != "running":
            print(f"library indexed: {body.get('state')}")
            return
        time.sleep(5)
    print("library indexing still running, going on")


def follow_artists():
    status, watches = call("GET", "/api/monitor/playlists")
    if status != 200:
        sys.exit(f"listing watches failed: {status} {watches}")
    followed = {w["name"].casefold() for w in watches if w.get("kind") == "artist" and w.get("name")}

    names = sorted(
        e.name for e in os.scandir(LIBRARY) if e.is_dir() and not e.name.startswith((".", "_"))
    )
    failed = 0
    for name in names:
        if name.casefold() in followed:
            continue
        status, found = call("GET", "/api/monitor/artist-suggestions/resolve", query={"name": name})
        if status != 200:
            print(f"{name}: lookup failed: {status} {found}")
            failed += 1
            continue
        if not found.get("url"):
            options = ", ".join(f"{c['name']} {c['url']}" for c in found.get("candidates", [])[:5])
            print(f"{name}: no single YouTube Music match, follow it in the web UI ({options or 'nothing found'})")
            continue
        status, body = call(
            "POST", "/api/monitor/playlists", {"url": found["url"], "interval_minutes": INTERVAL_MINUTES}
        )
        if status in (200, 201):
            print(f"{name}: following {found['url']}")
        elif status == 409:
            pass  # already followed under another spelling
        else:
            print(f"{name}: following failed: {status} {body}")
            failed += 1
    return failed


def main():
    wait_until_up()
    sign_in()
    status, body = call("POST", "/api/settings/update", SETTINGS)
    if status != 200:
        sys.exit(f"updating settings failed: {status} {body}")
    index_library()
    sys.exit(1 if follow_artists() else 0)


main()
