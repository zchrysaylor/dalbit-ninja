"""Unmap the placeholder glyphs in Korean_Calligraphy.ttf.

The font claims about 580 characters it never drew: most are blank, `# @` are scribbles and the
other ASCII symbols share one small circle. LÖVE only consults a fallback font for characters
the primary font does not map, so they have to leave the character map for `Fonts` to replace them.

Already applied to the checked-in font. Rerun after replacing it with an original:
    uvx --from fonttools python dev/clean_korean_calligraphy.py
"""

from pathlib import Path

from fontTools.ttLib import TTFont

PATH = Path(__file__).parent.parent / "fonts/korean-calligraphy/Korean_Calligraphy.ttf"
BLANKS = {0x20, 0xA0}
SCRIBBLES = {ord("#"), ord("@")}

font = TTFont(PATH, recalcTimestamp=False)
glyphs = font["glyf"]


def outline(name):
    points = glyphs[name].getCoordinates(glyphs)[0]
    left = min((x for x, _ in points), default=0)
    bottom = min((y for _, y in points), default=0)
    return tuple((x - left, y - bottom) for x, y in points)


circle = outline("asterisk")
best = font.getBestCmap()
if ord("*") not in best:
    raise SystemExit("Placeholders are already unmapped")

placeholders = {
    name
    for code, name in best.items()
    if code not in BLANKS and (code in SCRIBBLES or outline(name) in ((), circle))
}
removed = 0
for table in font["cmap"].tables:
    kept = {code: name for code, name in table.cmap.items() if name not in placeholders}
    removed = max(removed, len(table.cmap) - len(kept))
    table.cmap = kept

font.save(PATH)
print(f"Unmapped {removed} characters, kept {''.join(map(chr, sorted(font.getBestCmap())))}")
