"""Assemble a frames file (palette + `## name row col` blocks of 24x24 cells) into one sprite-text sheet."""
import sys
from pathlib import Path

CELL = 24
src = Path(sys.argv[1]).read_text()
pal_txt, body = src.split("\n---\n", 1)
pal = {}
for line in pal_txt.splitlines():
    if "=" in line and not line.startswith("#"):
        k, v = line.split("=", 1)
        pal[k.strip()] = v.split()[0]
frames = {}
order = []
cur = None
for line in body.splitlines():
    if line.startswith("##"):
        _, name, r, c = line.split()[:4]
        cur = (name, int(r), int(c)); frames[cur] = []; order.append(cur)
    elif cur and line.strip() and not line.startswith(";"):
        frames[cur].append(line.rstrip())
rows = max(k[1] for k in frames) + 1
cols = max(k[2] for k in frames) + 1
W, H = cols * CELL, rows * CELL
grid = [["."] * W for _ in range(H)]
for (name, r, c), lines in frames.items():
    # first line: '@ top' optional offset
    top = 0
    if lines and lines[0].startswith("@"):
        top = int(lines[0][1:]); lines = lines[1:]
    for y, ln in enumerate(lines):
        if len(ln) > CELL: sys.exit(f"{name}: row {y} too wide ({len(ln)})")
        for x, ch in enumerate(ln):
            if ch in " .": continue
            if ch not in pal: sys.exit(f"{name}: undefined key {ch!r}")
            grid[r * CELL + top + y][c * CELL + x] = ch
    if top + len(lines) > CELL: sys.exit(f"{name}: too tall")
out = Path(sys.argv[2])
head = [f"# Source: art/sprites/player-diag.png ({W}x{H}), built from dev/art/sprite-player-diag.frames.txt"] + [f"{k} = {v}" for k, v in pal.items()]
out.write_text("\n".join(head) + "\n---\n" + "\n".join("".join(r) for r in grid) + "\n")
print(f"wrote {out} {W}x{H}, {len(frames)} frames")
