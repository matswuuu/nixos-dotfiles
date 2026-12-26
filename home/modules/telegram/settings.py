"""Applies declarative settings to Telegram Desktop's tdata/settingss.

Usage:
  settings.py apply <tdata dir> <settings.json>   patch settingss in place
  settings.py dump <tdata dir>                    print the current values

Telegram keeps its global settings in one encrypted binary file. With no
local passcode the key is derived from a salt stored next to it (PBKDF2 with
an empty password), so it can be decrypted, patched and written back.
Per-account settings live elsewhere, encrypted with the passcode key, and are
not touched.

settings.json:
  {
    "scalePercent": 105,           top-level blocks (see TOP)
    "app": { "songVolume": 0.9 },  Core::Settings fields (see APP)
    "nightTheme": "/path/x.tdesktop-theme",
    "prefFiles": { "speech.groq_api_key": "/run/.../key" }
  }                                prefs read from files (secrets)

The Core::Settings layout mirrors Settings::serialize() in
Telegram/SourceFiles/core/core_settings.cpp of matswuuugram-desktop. If the
blob doesn't parse to exactly its length, the layout changed: nothing is
written and the script says so, so update APP from serialize().

Only safe to run while Telegram is closed: it rewrites the file on exit.
"""

import hashlib
import json
import os
import struct
import sys

from Crypto.Cipher import AES

# --- file container ---------------------------------------------------------

MAGIC = b"TDF$"


def read_tdf(path):
    data = open(path, "rb").read()
    if data[:4] != MAGIC:
        raise ValueError(f"{path}: not a TDF file")
    version = struct.unpack("<i", data[4:8])[0]
    body, md5 = data[8:-16], data[-16:]
    check = hashlib.md5(body + struct.pack("<i", len(body)) + data[4:8] + MAGIC)
    if check.digest() != md5:
        raise ValueError(f"{path}: bad checksum")
    return version, body


def write_tdf(path, version, body):
    v = struct.pack("<i", version)
    md5 = hashlib.md5(body + struct.pack("<i", len(body)) + v + MAGIC).digest()
    tmp = path + ".nix-tmp"
    with open(tmp, "wb") as f:
        f.write(MAGIC + v + body + md5)
    os.replace(tmp, path)


# --- local encryption (MTP "old" AES-IGE KDF) --------------------------------


def legacy_key(salt):
    return hashlib.pbkdf2_hmac("sha1", b"", salt, 4, 256)


def aes_params(msg_key, k):
    x = 8
    a = hashlib.sha1(msg_key + k[x : x + 32]).digest()
    b = hashlib.sha1(k[32 + x : 48 + x] + msg_key + k[48 + x : 64 + x]).digest()
    c = hashlib.sha1(k[64 + x : 96 + x] + msg_key).digest()
    d = hashlib.sha1(msg_key + k[96 + x : 128 + x]).digest()
    return a[:8] + b[8:20] + c[4:16], a[8:20] + b[:8] + c[16:20] + d[:8]


def xor(a, b):
    return bytes(i ^ j for i, j in zip(a, b))


def ige(data, key, iv, encrypt):
    cipher = AES.new(key, AES.MODE_ECB)
    prev_c, prev_p = (iv[:16], iv[16:]) if encrypt else (iv[:16], iv[16:])
    out = bytearray()
    for i in range(0, len(data), 16):
        block = data[i : i + 16]
        if encrypt:
            c = xor(cipher.encrypt(xor(block, prev_c)), prev_p)
            prev_c, prev_p = c, block
            out += c
        else:
            p = xor(cipher.decrypt(xor(block, prev_p)), prev_c)
            prev_c, prev_p = block, p
            out += p
    return bytes(out)


def decrypt(blob, k):
    msg_key = blob[:16]
    plain = ige(blob[16:], *aes_params(msg_key, k), encrypt=False)
    if hashlib.sha1(plain).digest()[:16] != msg_key:
        raise ValueError("wrong key (is a local passcode set?)")
    size = struct.unpack("<I", plain[:4])[0]
    return plain[4:size]


def encrypt(data, k):
    size = 4 + len(data)
    plain = struct.pack("<I", size) + data
    if len(plain) % 16:
        plain += os.urandom(16 - len(plain) % 16)
    msg_key = hashlib.sha1(plain).digest()[:16]
    return msg_key + ige(plain, *aes_params(msg_key, k), encrypt=True)


# --- QDataStream ------------------------------------------------------------


class Reader:
    def __init__(self, data):
        self.data, self.pos = data, 0

    def take(self, fmt):
        size = struct.calcsize(fmt)
        if self.pos + size > len(self.data):
            raise ValueError("unexpected end of data")
        (value,) = struct.unpack(fmt, self.data[self.pos : self.pos + size])
        self.pos += size
        return value

    def bytes_(self):
        size = self.take(">I")
        if size == 0xFFFFFFFF:
            return None
        if self.pos + size > len(self.data):
            raise ValueError("unexpected end of data")
        value = self.data[self.pos : self.pos + size]
        self.pos += size
        return value

    def at_end(self):
        return self.pos >= len(self.data)


def w_bytes(value):
    if value is None:
        return struct.pack(">I", 0xFFFFFFFF)
    return struct.pack(">I", len(value)) + value


SCALARS = {"i32": ">i", "u32": ">I", "i64": ">q", "u64": ">Q", "u16": ">H", "u8": ">B"}


def read_value(r, kind):
    if kind in SCALARS:
        return r.take(SCALARS[kind])
    if kind == "ba":
        v = r.bytes_()
        return None if v is None else v.hex()
    if kind == "qs":
        v = r.bytes_()
        return None if v is None else v.decode("utf-16-be")
    if kind == "u8s":  # QByteArray holding text (prefs)
        v = r.bytes_()
        return None if v is None else v.decode("latin-1")
    if isinstance(kind, tuple):  # (count kind, item kinds...)
        count = read_value(r, kind[0])
        items = kind[1:]
        if len(items) == 1:
            return [read_value(r, items[0]) for _ in range(count)]
        return [[read_value(r, i) for i in items] for _ in range(count)]
    raise ValueError(kind)


def write_value(value, kind):
    if kind in SCALARS:
        if isinstance(value, bool):
            value = int(value)
        return struct.pack(SCALARS[kind], value)
    if kind == "ba":
        return w_bytes(None if value is None else bytes.fromhex(value))
    if kind == "qs":
        return w_bytes(None if value is None else value.encode("utf-16-be"))
    if kind == "u8s":
        return w_bytes(None if value is None else value.encode("latin-1"))
    if isinstance(kind, tuple):
        items = kind[1:]
        out = write_value(len(value), kind[0])
        for item in value:
            if len(items) == 1:
                out += write_value(item, items[0])
            else:
                out += b"".join(write_value(v, k) for v, k in zip(item, items))
        return out
    raise ValueError(kind)


# --- Core::Settings::serialize() layout --------------------------------------

# Names starting with "_" are legacy/unused slots.
APP = [
    ("themesAccentColors", "ba"),
    ("adaptiveForWide", "i32"),
    ("moderateModeEnabled", "i32"),
    ("songVolume", "i32"),  # x 1e6
    ("videoVolume", "i32"),  # x 1e6
    ("askDownloadPath", "i32"),
    ("downloadPath", "qs"),
    ("downloadPathBookmark", "ba"),
    ("_one", "i32"),
    ("soundNotify", "i32"),
    ("desktopNotify", "i32"),
    ("flashBounceNotify", "i32"),
    ("notifyView", "i32"),
    ("nativeNotifications", "i32"),  # 0 default, 1 on, 2 off
    ("notificationsCount", "i32"),
    ("notificationsCorner", "i32"),
    ("autoLock", "i32"),
    ("_callOutputDeviceId", "qs"),
    ("_callInputDeviceId", "qs"),
    ("callOutputVolume", "i32"),
    ("callInputVolume", "i32"),
    ("callAudioDuckingEnabled", "i32"),
    ("lastSeenWarningSeen", "i32"),
    ("soundOverrides", ("i32", "qs", "qs")),
    ("sendFilesWay", "i32"),
    ("sendSubmitWay", "i32"),
    ("includeMutedCounter", "i32"),
    ("countUnreadMessages", "i32"),
    ("_exeLaunchWarning", "i32"),
    ("notifyAboutPinned", "i32"),
    ("loopAnimatedStickers", "i32"),
    ("largeEmoji", "i32"),
    ("replaceEmoji", "i32"),
    ("suggestEmoji", "i32"),
    ("suggestStickersByEmoji", "i32"),
    ("spellcheckerEnabled", "i32"),
    ("videoPlaybackSpeed", "i32"),
    ("videoPipGeometry", "ba"),
    ("dictionariesEnabled", ("i32", "u64")),
    ("autoDownloadDictionaries", "i32"),
    ("mainMenuAccountsShown", "i32"),
    ("tabbedSelectorSectionEnabled", "i32"),
    ("floatPlayerColumn", "i32"),
    ("floatPlayerCorner", "i32"),
    ("thirdSectionInfoEnabled", "i32"),
    ("dialogsWithChatWidthRatio", "i32"),  # x 1e6
    ("thirdColumnWidth", "i32"),
    ("thirdSectionExtendedBy", "i32"),
    ("notifyFromAll", "i32"),
    ("nativeWindowFrame", "i32"),
    ("_systemDarkMode", "i32"),
    ("cameraDeviceId", "qs"),
    ("ipRevealWarning", "i32"),
    ("groupCallPushToTalk", "i32"),
    ("groupCallPushToTalkShortcut", "ba"),
    ("groupCallPushToTalkDelay", "i64"),
    ("_callAudioBackend", "i32"),
    ("_disableCalls", "i32"),
    ("windowPosition", "ba"),
    ("recentEmojiPreload", ("i32", "qs", "u16")),
    ("emojiVariants", ("i32", "qs", "u8")),
    ("_disableOpenGLOld", "i32"),
    ("_noiseSuppressionOld", "i32"),
    ("workMode", "i32"),
    ("proxy", "ba"),
    ("hiddenGroupCallTooltips", "i32"),
    ("disableOpenGL", "i32"),
    ("photoEditorBrush", "ba"),
    ("groupCallNoiseSuppression", "i32"),
    ("voicePlaybackSpeed", "i32"),
    ("closeBehavior", "i32"),
    ("customDeviceModel", "qs"),
    ("playerRepeatMode", "i32"),
    ("playerOrderMode", "i32"),
    ("macWarnBeforeQuit", "i32"),
    ("accountsOrder", ("i32", "u64")),
    ("_hardwareAcceleratedVideoOld", "i32"),
    ("chatQuickAction", "i32"),
    ("hardwareAcceleratedVideo", "i32"),
    ("suggestAnimatedEmoji", "i32"),
    ("cornerReaction", "i32"),
    ("translateButtonEnabled", "i32"),
    ("skipLanguages", ("i32", "u64")),
    ("rememberedDeleteMessageOnlyForYou", "i32"),
    ("translateChatEnabled", "i32"),
    ("translateTo", "u64"),
    ("hideChatName", "i32"),
    ("hideAccountName", "i32"),
    ("hideTotalUnread", "i32"),
    ("mediaViewPosition", "ba"),
    ("ignoreBatterySaving", "i32"),
    ("macRoundIconDigest", "u64"),
    ("storiesClickTooltipHidden", "i32"),
    ("recentEmojiSkip", ("i32", "qs")),
    ("trayIconMonochrome", "i32"),
    ("ttlVoiceClickTooltipHidden", "i32"),
    ("playbackDeviceId", "qs"),
    ("captureDeviceId", "qs"),
    ("callPlaybackDeviceId", "qs"),
    ("callCaptureDeviceId", "qs"),
    ("ivPosition", "ba"),
    ("noWarningExtensions", "qs"),
    ("customFontFamily", "qs"),
    ("dialogsNoChatWidthRatio", "i32"),  # x 1e6
    ("systemUnlockEnabled", "i32"),
    ("weatherInCelsius", "i32"),
    ("tonsiteStorageToken", "ba"),
    ("includeMutedCounterFolders", "i32"),
    ("chatFiltersHorizontal", "i32"),
    ("skipToastsInFocus", "i32"),
    ("recordVideoMessages", "i32"),
    ("videoQuality", "u32"),
    ("ivZoom", "i32"),
    ("systemDarkModeEnabled", "i32"),
    ("quickDialogAction", "i32"),
    ("notificationsVolume", "u16"),
    ("notificationsDisplayChecksum", "i32"),
    ("callPanelPosition", "ba"),
    ("cornerReply", "i32"),
    ("systemAccentColorEnabled", "i32"),
    ("usePlatformTranslation", "i32"),
    ("systemTextReplace", "i32"),
    ("prefs", ("u32", "u8s", "u8s")),
    ("audioPlaybackSpeed", "i32"),
    ("mediaGridZoomStep", "i32"),
    ("pullToNextChannel", "i32"),
    ("chatFiltersTabsMode", "i32"),
    ("_languageCodesFormat", "i32"),
    ("skipTranslationLanguageCodes", ("i32", "qs")),
    ("translateToCode", "qs"),
    ("sendSilentByDefault", "i32"),
]

# Values stored scaled by 1e6 in the blob; written as plain floats in Nix.
SCALED = {
    "songVolume",
    "videoVolume",
    "dialogsWithChatWidthRatio",
    "dialogsNoChatWidthRatio",
}

# --- top-level blocks of settingss (Storage::details dbi*) --------------------

DBI = {
    0x06: ("autoStart", "i32"),
    0x07: ("startMinimized", "i32"),
    0x1D: ("sendToMenu", "i32"),
    0x0A: ("seenTrayTooltip", "i32"),
    0x0C: ("autoUpdate", "i32"),
    0x0D: ("lastUpdateCheck", "i32"),
    0x58: ("scalePercent", "i32"),
    0x60: ("fallbackProductionConfig", "ba"),
    0x5E: ("applicationSettings", "ba"),
    0x23: ("dialogLastPath", "qs"),
    0x57: ("powerSaving", "i32"),
    0x54: ("themeKey", ("u64", "u64", "u32")),  # day, night, night mode on
    0x61: ("backgroundKey", ("u64", "u64")),
    0x55: ("tileBackground", ("i32", "i32")),
    0x4E: ("langPackKey", "u64"),
    0x5A: ("languagesKey", "u64"),
}
TOP = {name for name, _ in DBI.values()} - {
    "fallbackProductionConfig",
    "applicationSettings",
    "themeKey",
    "backgroundKey",
}


def read_block(r, kind):
    if isinstance(kind, tuple):
        return [read_value(r, k) for k in kind]
    return read_value(r, kind)


def write_block(value, kind):
    if isinstance(kind, tuple):
        return b"".join(write_value(v, k) for v, k in zip(value, kind))
    return write_value(value, kind)


def parse_settings(plain):
    r = Reader(plain)
    blocks = []
    while not r.at_end():
        dbi = r.take(">I")
        if dbi not in DBI:
            raise ValueError(f"unknown settings block 0x{dbi:x}")
        blocks.append([dbi, read_block(r, DBI[dbi][1])])
    return blocks


def serialize_settings(blocks):
    return b"".join(
        struct.pack(">I", dbi) + write_block(value, DBI[dbi][1])
        for dbi, value in blocks
    )


def parse_app(blob):
    """Fields in order; a file from an older version just stops early
    (Telegram reads the newer trailing fields only when present)."""
    r = Reader(blob)
    app = {}
    for name, kind in APP:
        if r.at_end():
            break
        app[name] = read_value(r, kind)
    if not r.at_end():
        raise ValueError(f"{len(blob) - r.pos} bytes left after parsing")
    return app


def serialize_app(app):
    out = b""
    for name, kind in APP:
        if name not in app:
            break
        out += write_value(app[name], kind)
    return out


# --- theme record (Local::writeTheme layout, path only) -----------------------


def theme_key(path):
    """A stable file key for a theme path, never 0."""
    return int.from_bytes(hashlib.sha1(path.encode()).digest()[:8], "little") or 1


def file_part(key):
    return "".join("0123456789ABCDEF"[(key >> (4 * i)) & 15] for i in range(16))


def theme_record(path):
    # Empty content and cache: on start Telegram sees the file at path differ
    # from the (empty) saved content, loads it and rebuilds the cache.
    q = lambda s: write_value(s, "qs")
    return (
        w_bytes(b"")  # content
        + q("special://new_tag")
        + q(path)  # absolute
        + q("")  # relative
        + struct.pack(">QQ", 0, 0)  # cloud id, access hash
        + q("")  # slug
        + q("")  # title
        + struct.pack(">Q", 0)  # document id
        + struct.pack(">i", 0)  # field1
        + struct.pack(">ii", 0, 0)  # cache palette/content checksums
        + w_bytes(b"")  # cache colors
        + w_bytes(b"")  # cache background
        + struct.pack(">I", 0)  # field2
    )


# --- commands -----------------------------------------------------------------


def load(tdata):
    path = os.path.join(tdata, "settingss")
    version, body = read_tdf(path)
    r = Reader(body)
    salt = r.bytes_()
    key = legacy_key(salt)
    blocks = parse_settings(decrypt(r.bytes_(), key))
    return path, version, salt, key, blocks


def apply(tdata, config):
    path, version, salt, key, blocks = load(tdata)
    by_name = {DBI[dbi][0]: block for block in blocks for dbi in [block[0]]}

    app_block = by_name["applicationSettings"]
    app = parse_app(bytes.fromhex(app_block[1]))
    known = {name for name, _ in APP}
    for name, value in config.get("app", {}).items():
        if name not in known:
            raise ValueError(f"unknown app setting {name!r}")
        if name not in app:
            # Written by an older version; Telegram fills it in on its next
            # save, so it applies from the launch after that.
            print(f"telegram-settings: {name} not in file yet", file=sys.stderr)
            continue
        if name in SCALED:
            value = round(value * 1_000_000)
        if name == "prefs":
            # Merge: the map also holds Telegram's own state (window layout).
            merged = dict(app[name])
            merged.update(value)
            value = sorted(merged.items())
        app[name] = value

    # Prefs whose values are secrets, read at launch from files (sops).
    pref_files = config.get("prefFiles", {})
    if pref_files and "prefs" in app:
        merged = dict(app["prefs"])
        for name, file in pref_files.items():
            try:
                merged[name] = open(file).read().strip()
            except OSError as e:
                print(f"telegram-settings: {name}: {e}", file=sys.stderr)
        app["prefs"] = sorted(merged.items())
    app_block[1] = serialize_app(app).hex()

    for name, value in config.get("top", {}).items():
        if name not in TOP:
            raise ValueError(f"unknown top-level setting {name!r}")
        if isinstance(value, bool):
            value = int(value)
        if name in by_name:
            by_name[name][1] = value
        else:
            dbi = next(d for d, (n, _) in DBI.items() if n == name)
            blocks.append([dbi, value])

    theme = config.get("nightTheme")
    if theme:
        tkey = theme_key(theme)
        record = encrypt(theme_record(theme), key)
        write_tdf(os.path.join(tdata, file_part(tkey) + "s"), version, w_bytes(record))
        if "themeKey" in by_name:
            by_name["themeKey"][1] = [by_name["themeKey"][1][0], tkey, 1]
        else:
            blocks.append([0x54, [0, tkey, 1]])

    plain = serialize_settings(blocks)
    write_tdf(path, version, w_bytes(salt) + w_bytes(encrypt(plain, key)))


def dump(tdata):
    _, _, _, _, blocks = load(tdata)
    out = {}
    for dbi, value in blocks:
        name = DBI[dbi][0]
        if name == "applicationSettings":
            app = parse_app(bytes.fromhex(value))
            for n in SCALED:
                app[n] = app[n] / 1_000_000
            out["app"] = app
        elif name != "fallbackProductionConfig":
            out[name] = value
    print(json.dumps(out, indent=2, ensure_ascii=False))


def main():
    cmd, tdata = sys.argv[1], sys.argv[2]
    if cmd == "dump":
        dump(tdata)
    elif cmd == "apply":
        config = json.load(open(sys.argv[3]))
        if not os.path.exists(os.path.join(tdata, "settingss")):
            return  # first launch: Telegram creates it, applied next time
        try:
            apply(tdata, config)
        except (ValueError, KeyError) as e:
            print(f"telegram-settings: not applied: {e}", file=sys.stderr)
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
