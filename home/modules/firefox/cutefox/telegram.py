"""cutefox for Telegram (matswuuugram): pywal colors + wallpaper -> .tdesktop-theme.

Usage: telegram.py <base colors.tdesktop-theme> <pywal colors.json> <wallpaper> <out>

The base is materialgram's own dark theme ("Google Dark"), a complete
palette built around one olive accent and olive-tinted grays. Every color of
that family is moved onto the wallpaper palette: grays onto the bg -> fg ramp,
accent shades onto the wallpaper's accent (same lightness steps), and
anything in between is a mix of the two by how colorful it was. Colors
outside the family (red errors, green online, peer name colors) stay as they
are. A few keys are then set the way cutefox's userChrome.css colors Firefox.

Telegram watches the applied theme file and reloads it when it changes, so
the output is written atomically to the same path on every rotation.
"""

import colorsys
import io
import json
import os
import re
import sys
import zipfile

from PIL import Image

# Base theme anchors (Google Dark).
BASE_BG = (0x1B, 0x1C, 0x17)
BASE_FG = (0xE3, 0xE3, 0xD9)
BASE_ACCENT = (0xB9, 0xCF, 0x7A)
# Hues of the base's accent family, in degrees.
FAMILY_HUES = (55, 95)
# Below this chroma a color counts as a plain gray, whatever its hue.
GRAY_CHROMA = 0.05

# Bubbles let the wallpaper show through a little, like cutefox's cards.
BUBBLE_ALPHA = 0xE6
# Biggest wallpaper side; Telegram caps theme files at 5 MB.
WALL_MAX = 2560


def parse(value):
    value = value.lstrip("#")
    rgb = tuple(int(value[i : i + 2], 16) for i in (0, 2, 4))
    alpha = int(value[6:8], 16) if len(value) == 8 else None
    return rgb, alpha 


def fmt(rgb, alpha=None):
    out = "#" + "".join(f"{round(max(0, min(255, c))):02x}" for c in rgb)
    return out if alpha is None else out + f"{alpha:02x}"


def mix(a, b, t):
    """color-mix(in srgb, a, b t)."""
    return tuple(x + (y - x) * t for x, y in zip(a, b))


def hls(rgb):
    return colorsys.rgb_to_hls(*(c / 255 for c in rgb))


def from_hls(h, l, s):
    return tuple(c * 255 for c in colorsys.hls_to_rgb(h, l, s))


def chroma(rgb):
    return (max(rgb) - min(rgb)) / 255


def vivid(rgb):
    return (max(rgb) - min(rgb)) + max(rgb) / 4


class Remap:
    def __init__(self, bg, fg, accent):
        self.bg, self.fg, self.accent = bg, fg, accent
        self.l_bg = hls(BASE_BG)[1]
        self.l_fg = hls(BASE_FG)[1]
        self.l_acc = hls(BASE_ACCENT)[1]
        self.c_acc = chroma(BASE_ACCENT)
        self.new_acc = hls(accent)

    def in_family(self, rgb):
        if chroma(rgb) < GRAY_CHROMA:
            return True
        hue = hls(rgb)[0] * 360
        return FAMILY_HUES[0] <= hue <= FAMILY_HUES[1]

    def neutral(self, l):
        """The base gray of lightness l, on the new bg -> fg ramp."""
        if l < self.l_bg:
            return mix((0, 0, 0), self.bg, l / self.l_bg)
        if l > self.l_fg:
            return mix(self.fg, (255, 255, 255), (l - self.l_fg) / (1 - self.l_fg))
        return mix(self.bg, self.fg, (l - self.l_bg) / (self.l_fg - self.l_bg))

    def accented(self, l):
        """The new accent, as much lighter or darker as l is from the base's."""
        h, la, s = self.new_acc
        if l <= self.l_acc:
            target = la * l / self.l_acc
        else:
            target = la + (1 - la) * (l - self.l_acc) / (1 - self.l_acc)
        return from_hls(h, target, s)

    def __call__(self, rgb):
        if not self.in_family(rgb):
            return rgb
        l = hls(rgb)[1]
        weight = max(0.0, min(1.0, (chroma(rgb) - 0.03) / (self.c_acc - 0.03)))
        return mix(self.neutral(l), self.accented(l), weight)


LINE = re.compile(r"^\s*([A-Za-z0-9_]+)\s*:\s*([^;]+?)\s*;")


def main(base_path, colors_path, wall_path, out_path):
    with open(colors_path) as f:
        wal = json.load(f)
    bg = parse(wal["special"]["background"])[0]
    fg = parse(wal["special"]["foreground"])[0]
    # Same accents as theme.jq: the two most vivid palette colors.
    accents = sorted(
        (parse(wal["colors"][f"color{i}"])[0] for i in range(1, 7)),
        key=vivid,
        reverse=True,
    )
    accent, accent2 = accents[0], accents[1]
    remap = Remap(bg, fg, accent)

    palette = {}
    with open(base_path) as f:
        for line in f:
            m = LINE.match(line)
            if not m:
                continue
            name, value = m.groups()
            if value.startswith("#"):
                rgb, alpha = parse(value)
                value = fmt(remap(rgb), alpha)
            palette[name] = value  # references to other keys stay as they are

    # cutefox touches, matching userChrome.css / userContent.css:
    # --cute-soft (accent 28%) for outgoing bubbles and the active chat,
    # links in accent2, translucent bubbles over the wallpaper.
    soft = mix(bg, accent, 0.28)
    palette["msgOutBg"] = fmt(soft, BUBBLE_ALPHA)
    palette["msgOutBgSelected"] = fmt(mix(bg, accent, 0.42), BUBBLE_ALPHA)
    for key in ("msgInBg", "msgInBgSelected"):
        palette[key] = fmt(parse(palette[key])[0], BUBBLE_ALPHA)
    for key in ("dialogsBgActive", "sideBarBgActive"):
        palette[key] = fmt(soft)
    for key in ("dialogsRippleBgActive", "sideBarBgRipple"):
        palette[key] = fmt(mix(bg, accent, 0.4))
    for key in (
        "historyLinkInFg",
        "historyLinkInFgSelected",
        "historyLinkOutFg",
        "historyLinkOutFgSelected",
    ):
        palette[key] = fmt(accent2)

    colors = "".join(f"{k}: {v};\n" for k, v in palette.items())

    wall = Image.open(wall_path).convert("RGB")
    wall.thumbnail((WALL_MAX, WALL_MAX))
    jpg = io.BytesIO()
    wall.save(jpg, "JPEG", quality=88)

    tmp = out_path + ".tmp"
    with zipfile.ZipFile(tmp, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("colors.tdesktop-theme", colors)
        z.writestr("background.jpg", jpg.getvalue(), zipfile.ZIP_STORED)
    os.replace(tmp, out_path)


if __name__ == "__main__":
    main(*sys.argv[1:5])
