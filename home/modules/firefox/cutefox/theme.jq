# pywal colors.json -> cutefox theme.css. Accents are the two most vivid
# palette colors, so they pop even when pywal's color4 is muddy.
# Usage: jq -r --arg wall file:///path/to/wallpaper.jpg -f theme.jq colors.json

def hex2: ascii_downcase | explode | map(if . >= 97 then . - 87 else . - 48 end) | .[0] * 16 + .[1];
def rgb: [.[1:3], .[3:5], .[5:7]] | map(hex2);
def vivid: rgb | (max - min) + max / 4;

([.colors.color1, .colors.color2, .colors.color3, .colors.color4, .colors.color5, .colors.color6]
  | sort_by(vivid) | reverse) as $acc
| ":root {",
  "  --cute-wall: url(\"\($wall)\");",
  "  --cute-bg: \(.special.background);",
  "  --cute-fg: \(.special.foreground);",
  "  --cute-accent: \($acc[0]);",
  "  --cute-accent2: \($acc[1]);",
  "}"
