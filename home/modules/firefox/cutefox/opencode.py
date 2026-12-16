"""cutefox for OpenCode: pywal colors -> OpenCode CLI theme (V2 theme.json).

Usage: opencode.py <pywal colors.json> <out theme.json>

Colors only (a terminal app can't show the wallpaper), set the way cutefox
colors Firefox and Discord: the wallpaper's dark bg, text pushed from its fg
toward white, surfaces lightly tinted with fg, the soft accent (28%) for
selection and outlines, links in accent2. Status colors (errors, diffs,
syntax) keep their usual hues but take the accent's lightness and
saturation, so they sit in the same pastel family.

OpenCode re-reads its themes directory on SIGUSR2; cutefox-rotate sends it
to the running TUIs after writing the file (atomically, on every rotation).
"""

import colorsys
import json
import os
import sys

WHITE = (255, 255, 255)
BLACK = (0, 0, 0)

# Hue (degrees) of each base hue OpenCode knows.
HUES = {
    "red": 355,
    "orange": 25,
    "yellow": 45,
    "green": 140,
    "cyan": 180,
    "blue": 215,
    "purple": 275,
}
STEPS = ("100", "200", "300", "400", "500", "600", "700", "800", "900")


def parse(value):
    value = value.lstrip("#")
    return tuple(int(value[i : i + 2], 16) for i in (0, 2, 4))


def fmt(rgb):
    return "#" + "".join(f"{round(max(0, min(255, c))):02x}" for c in rgb)


def mix(a, b, t):
    """color-mix(in srgb, a, b t)."""
    return tuple(x + (y - x) * t for x, y in zip(a, b))


def vivid(rgb):
    return (max(rgb) - min(rgb)) + max(rgb) / 4


def clamp(x, lo, hi):
    return max(lo, min(hi, x))


def ramp(color, bg):
    """A dark-mode hue scale: 100 lighter than the color, 200 the color
    itself, then down toward bg. 600 is cutefox's --cute-soft (28%), 500
    roughly its --cute-glow (45%)."""
    return dict(
        zip(
            STEPS,
            map(
                fmt,
                (
                    mix(color, WHITE, 0.45),
                    color,
                    mix(color, bg, 0.2),
                    mix(color, bg, 0.38),
                    mix(color, bg, 0.55),
                    mix(color, bg, 0.72),
                    mix(color, bg, 0.82),
                    mix(color, bg, 0.9),
                    mix(color, bg, 0.95),
                ),
            ),
        )
    )


def neutral(bg, fg):
    """Grays on the bg -> fg line; text levels as in discord.css (fg pushed
    toward white), surfaces as its fg-tinted --bg-1/--bg-2."""
    return dict(
        zip(
            STEPS,
            map(
                fmt,
                (
                    mix(fg, WHITE, 0.5),
                    mix(fg, WHITE, 0.3),
                    fg,
                    mix(bg, fg, 0.68),
                    mix(bg, fg, 0.32),
                    mix(bg, fg, 0.16),
                    mix(bg, fg, 0.1),
                    bg,
                    mix(bg, BLACK, 0.4),
                ),
            ),
        )
    )


def pastel(hue, accent):
    """The base hue at the accent's lightness and saturation, kept in a
    range where it still reads as that hue on a dark background."""
    _, l, s = colorsys.rgb_to_hls(*(c / 255 for c in accent))
    l = clamp(l, 0.62, 0.76)
    s = clamp(s, 0.45, 0.75)
    return tuple(c * 255 for c in colorsys.hls_to_rgb(hue / 360, l, s))


def theme(bg, fg, accent, accent2):
    a2 = fmt(accent2)
    hue = {name: ramp(pastel(h, accent), bg) for name, h in HUES.items()}
    hue["gray"] = neutral(bg, fg)
    hue["accent"] = ramp(accent, bg)
    hue["interactive"] = "$hue.accent"
    hue["neutral"] = "$hue.gray"

    base = {
        "categorical": ["accent", "cyan", "green", "orange", "blue", "purple", "red"],
        "text": {
            "base": "$hue.neutral.200",
            "muted": "$hue.neutral.400",
            "action": {
                # Selected rows: bright text on the soft accent, like
                # Firefox's menus and Discord's hover.
                "primary": {
                    "base": "$text.base",
                    "$disabled": "$hue.neutral.500",
                    "$focused": "$hue.neutral.100",
                    "$selected": "$hue.accent.200",
                },
                "secondary": {"base": "$text.muted", "$hovered": "$text.base"},
                "destructive": {"base": "$hue.neutral.800", "$disabled": "$hue.neutral.400"},
            },
            "formfield": {
                "base": "$hue.neutral.200",
                "$hovered": "$hue.accent.200",
                "$focused": "$hue.accent.200",
                "$pressed": "$hue.accent.200",
                "$disabled": "$hue.neutral.400",
                "$selected": "$hue.accent.200",
            },
            "feedback": {
                "error": {"base": "$hue.red.200"},
                "warning": {"base": "$hue.yellow.200"},
                "success": {"base": "$hue.green.200"},
                "info": {"base": "$hue.cyan.200"},
            },
        },
        "background": {
            "base": "$hue.neutral.800",
            "raised": {
                "base": "$hue.neutral.700",
                "high": "$hue.neutral.600",
                "max": "$hue.neutral.500",
            },
            "action": {
                "primary": {
                    "base": "transparent",
                    "$hovered": "$hue.accent.700",
                    "$focused": "$hue.accent.600",
                    "$selected": "transparent",
                },
                "secondary": {"base": "transparent"},
                "destructive": {"base": "$hue.red.200"},
            },
            "formfield": {"base": "$background.base"},
            "feedback": {
                "error": {"base": "$background.base"},
                "warning": {"base": "$background.base"},
                "success": {"base": "$background.base"},
                "info": {"base": "$background.base"},
            },
        },
        # The cards' soft accent outline.
        "border": {"base": "$hue.accent.600"},
        "scrollbar": {"base": "$hue.accent.500"},
        "diff": {
            "text": {
                "added": "$hue.green.200",
                "removed": "$hue.red.200",
                "context": "$hue.neutral.400",
                "hunkHeader": "$hue.accent.300",
            },
            "background": {
                "added": "$hue.green.800",
                "removed": "$hue.red.800",
                "context": "$hue.neutral.700",
            },
            "highlight": {"added": "$hue.green.100", "removed": "$hue.red.100"},
            "lineNumber": {
                "text": "$hue.neutral.400",
                "background": {"added": "$hue.green.700", "removed": "$hue.red.700"},
            },
        },
        "syntax": {
            "comment": "$hue.neutral.400",
            "keyword": "$hue.accent.200",
            "function": a2,
            "variable": "$hue.red.200",
            "string": "$hue.green.200",
            "number": "$hue.orange.200",
            "type": "$hue.yellow.200",
            "operator": "$hue.cyan.200",
            "punctuation": "$hue.neutral.300",
        },
        "markdown": {
            "text": "$hue.neutral.200",
            "heading": "$hue.accent.200",
            "link": a2,
            "linkText": "$hue.accent.100",
            "code": "$hue.green.200",
            "blockQuote": "$hue.neutral.300",
            "emphasis": "$hue.yellow.200",
            "strong": "$hue.accent.100",
            "horizontalRule": "$hue.accent.600",
            "listItem": "$hue.accent.200",
            "listEnumeration": a2,
            "image": a2,
            "imageText": "$hue.accent.100",
            "codeBlock": "$hue.neutral.200",
        },
        # Dialogs as near-solid cards, like cutefox's popups.
        "@dialog": {
            "background": {
                "base": "$background.raised.base",
                "action": {"primary": {"$hovered": "$hue.accent.700"}},
            }
        },
    }

    return {
        "$schema": "https://opencode.ai/theme.json",
        "base": base,
        "dark": {"hue": hue},
    }


def main(colors_path, out_path):
    with open(colors_path) as f:
        wal = json.load(f)
    bg = parse(wal["special"]["background"])
    fg = parse(wal["special"]["foreground"])
    # Same accents as theme.jq: the two most vivid palette colors.
    accents = sorted(
        (parse(wal["colors"][f"color{i}"]) for i in range(1, 7)),
        key=vivid,
        reverse=True,
    )

    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    tmp = out_path + ".tmp"
    with open(tmp, "w") as f:
        json.dump(theme(bg, fg, accents[0], accents[1]), f, indent=2)
        f.write("\n")
    os.replace(tmp, out_path)


if __name__ == "__main__":
    main(*sys.argv[1:3])
