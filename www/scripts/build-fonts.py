"""Build the site's web fonts from full TTFs.

    uvx --with brotli --from fonttools python scripts/build-fonts.py Dokdo-Regular.ttf

The OpenMono families are read from ~/Library/Fonts. Dokdo is at https://fonts.google.com/specimen/Dokdo.
"""

from pathlib import Path
import sys

from fontTools.subset import Options, Subsetter
from fontTools.ttLib import TTFont

WWW = Path(__file__).parent.parent
INSTALLED = Path.home() / "Library/Fonts"
OUT = WWW / "public/fonts"

# Every character the pages and labs use, plus Latin-1 so ordinary edits need no rebuild.
SOURCES = [p for p in (WWW / "src").rglob("*") if p.suffix in {".astro", ".mdx", ".ts"}]
SOURCES += [WWW.parent / "src", WWW.parent / "dev"]
used = set()
for source in SOURCES:
    for path in source.rglob("*.lua") if source.is_dir() else [source]:
        used |= set(map(ord, path.read_text()))
LATIN = set(range(0x20, 0x7F)) | set(range(0xA0, 0x100)) | {ord(c) for c in "–—‘’“”…"}


def build(font, name, unicodes):
    options = Options()
    options.flavor = "woff2"
    options.layout_features = ["calt", "ccmp", "kern", "liga", "locl", "mark", "mkmk"]
    subsetter = Subsetter(options)
    subsetter.populate(unicodes=unicodes)
    subsetter.subset(font)
    font.flavor = "woff2"
    font.save(OUT / f"{name}.woff2")
    print(f"{name}: {(OUT / f'{name}.woff2').stat().st_size / 1024:.1f} KB")


calligraphy = TTFont(WWW.parent / "fonts/korean-calligraphy/Korean_Calligraphy.ttf")
# Headings use curly quotes, which the font lacks. Its straight ones are drawn as brush strokes, so reuse them.
codes = dict(calligraphy.getBestCmap())
for table in calligraphy["cmap"].tables:
    if table.isUnicode():
        for curly, straight in {"‘": "'", "’": "'", "“": '"', "”": '"'}.items():
            table.cmap[ord(curly)] = codes[ord(straight)]
build(calligraphy, "korean-calligraphy", calligraphy.getBestCmap().keys())

for family, name, styles in [
    ("OpenMonoKinky", "openmono-kinky", ("Regular", "Bold", "Italic")),
    ("OpenMonoNerd", "openmono-nerd", ("Regular", "Bold", "Italic")),
]:
    for style in styles:
        build(TTFont(INSTALLED / f"{family}-{style}.ttf"), f"{name}-{style.lower()}", LATIN | used)

build(TTFont(sys.argv[1]), "dokdo-title", {ord(c) for c in "달빛 닌자"})
