# Sprite text references

Each `.txt` file corresponds to a PNG of the same name in `art/`. The palette is above `---`; below it, each character is one pixel at the PNG's original resolution. Keys are local to each file, so compare hex values across files. `.` means fully transparent; any RGB values hidden under those pixels are omitted. Eight-digit hex values preserve partial opacity.

## Where to start

- Characters: [player](sprite-player.txt) has 16×17 frames; [camo red](sprite-camo-red.txt) has 16×16 frames.
- [Diagonal player](sprite-player-diag.txt) has 24×24 frames facing down-right and up-right (flip for left), with idle, walk, and roll rows. `dev/art/gen-sprite-player-diag.py` writes its per-frame blocks to `dev/art/sprite-player-diag.frames.txt` (which documents the layout), and `dev/art/build-sprite-sheet.py` assembles them into this file.
- Style reference (not used in game): [Challacade's Moonshire player](challacade-player.txt) has 24×24 frames facing down-right (rows 1–4: idle, walk, attack, roll) and up-right (rows 5–8), flipped for left.
- Props and icons: [little blue chest](husk-chest-little-blue.txt) has two 16×16 frames; [shuriken](Shuriken.txt) is a single 15×15 sprite.
- Terrain: [floor](ninja-floor.txt), [nature](ninja-nature.txt), and [camp](ninja-camp.txt) use 16×16 tiles in the Tiled maps.
- UI: `ninja-theme-wood-*.txt` includes panels, arrows, buttons, sliders, and their state variants.
- Frog: use [the 1× sprite](sprite-frog_1x.txt), which keeps the color names from [the original sprite text](../sprite-frog.txt). [The preview](sprite-frog_view.txt) also has a text copy, but its scaling, grid, and backgrounds aren't part of the sprite.

## Read one frame or tile

From the repo root, use this to print the first player frame and just its colors. Change `x`, `y`, `w`, and `h` to read another window. Coordinates start at zero in the top-left corner.

```sh
python3 - <<'PY'
from pathlib import Path

x, y, w, h = 0, 0, 16, 17
palette, grid = Path("art/text/sprite-player.txt").read_text().split("\n---\n", 1)
rows = [row[x:x + w] for row in grid.splitlines()[y:y + h]]
used = set("".join(rows)) - {"."}
for line in palette.splitlines():
    if line and line[0] in used:
        print(line)
print("---")
print("\n".join(rows))
PY
```

The pixel-art skill's `tools/grid.py render` can read these files directly. Rendering isn't needed to study the grids.
