"""Generate every frame of art/sprites/player-diag.png into dev/art/sprite-player-diag.frames.txt.

Edit the head/body/ball blocks here, then rebuild:
    python3 dev/art/gen-sprite-player-diag.py
    python3 dev/art/build-sprite-sheet.py dev/art/sprite-player-diag.frames.txt art/text/sprite-player-diag.txt
and render the PNG from the sprite text with the pixel-art skill's tools/grid.py.
"""
from pathlib import Path

HEADER = """# Frames for art/sprites/player-diag.png (24x24 cells). Build with:
#   python3 dev/art/build-sprite-sheet.py dev/art/sprite-player-diag.frames.txt art/text/sprite-player-diag.txt
# Each "## name row col" block is one cell (0-based); "@N" is the block's first row in the cell.
# Every frame faces right; flip horizontally for left. Feet rest on row 21, bottom outline on row 22.
#   row 0  down-right idle   0 idle, 1 blink
#   row 1  down-right walk   0-3 (0 and 2 are contact poses 1px lower, 1 and 3 are passing poses)
#   row 2  down-right roll   0 tuck, 1-3 tumble (turns clockwise), 4 landing squash
#   row 3  up-right idle     0
#   row 4  up-right walk     0-3
#   row 5  up-right roll     0 tuck, 1-3 tumble, 4 landing squash
"""

PALETTE = """o = #2a1a22  outline
k = #7a4636  fur shadow
D = #b0764e  fur
L = #d29c6a  fur light
F = #f6dfba  face / hands / feet
f = #e0a890  skin shadow
A = #23366a  band dark
B = #3a62a8  band
C = #5f9ad8  band light
E = #aeb8c4  plate
G = #f2f6f8  plate glint / dust
"""


def rows(s):
    return s.strip("\n").split("\n")


# ---- heads: 12 rows, top on cell row 3 when standing ----
HEAD_D = rows("""
..........oooooo........
........ooLLLLLDoo......
.......oLLLLDDDDDko.....
......oLLDDDDDDDDkko....
..ooooCCCCCCCCCCEGCo....
.oCBAABBBBBBBBBBEEBo....
.oBAokkoDDDDDFFFFFFFo...
..ookoooDDDFFFFoFFoFo...
...oDFfoDDDFFFFoFFoFFo..
...oDffoDDDDFFFFFFFFFo..
....oookDDDDDFFFFffFo...
.....okkkDDDDDfffffo....
""")
HEAD_U = rows("""
..........oooooo........
........ooLLLLLDoo......
.......oLLLLLDDDDDo.....
......oLLDDLDDDDDDko....
.....ooCCCCCCCCCCCCo....
...ooBBABBBBBBBBBBAoo...
..oCBoAALLDDDDDDDkoLDo..
..oCBooLDLLDDDDDkkokDo..
..oBAo.oDDDLLDDDkfokoo..
...oo..okDDDDDDkkfoo....
........okDDDDkkkoo.....
.......ookkkkkkkoo......
""")
# HEAD_D hangs its band tails at rest; these patches lift them for the walk
TAILS_D_UP = {  # contact frames: tails streaming up and back
    2: "..oo..",
    3: ".oCBo.",
    4: "..oBBo",
    5: "...oAA",
    6: ".....",
    7: "...",
    8: "...",
    9: "...",
    10: "....",
}
TAILS_D_ALT = {  # passing frames: tails streaming level
    3: ".ooo..",
    4: ".oCBBo",
    5: "..ooAA",
    6: ".....",
    7: "...",
    8: "...",
    9: "...",
    10: "....",
}
# back band tails: the tips swing one pixel on the passing frames
TAILS_U_ALT = {
    7: ".oCBo.",
    8: ".oBAo.",
    9: "..oo..",
}
# ---- front bodies (down-right). Standing poses are 8 rows (head top on row 3),
# contact poses 7 rows (the whole figure drops 1px). The tail sits at the back-left.
BODY_D_IDLE = rows("""
..oo..okkkDDDDDDkko.....
.oLDo.oLDkDDFFFFDDDo....
.oDo.oLDkDDFFFFFfkDo....
.oDo.oDDkABBBBBBBAkDo...
..oDooFFoDDDDDDDkoFFo...
...oDDoffkDDokDDkoffo...
....oo.oFFfooFFfooo.....
.......oooo..oooo.......
""")
# contact 1: near leg forward (foot right, on the ground), far leg back (foot raised 1px);
# near hand swings back, far hand forward
BODY_D_C1 = rows("""
..oo..okkkDDDDDDkko.....
.oLDo.oLDkDDFFFFDDDo....
.oDo.oFFkABBBBBBBAkFFo..
..oDooffoDDDDDDDkoffo...
...oDDookDDDDokDDooo....
....oo..okFFFfoFFfo.....
.........ooooo.ooo......
""")
# contact 2: far leg forward, near leg back; near hand forward over the belly, far hand back
BODY_D_C2 = rows("""
..oo..okkkDDDDDDkko.....
.oLDo.oLDkDDFFFFDDDo....
.oDo.oFFkABBBBBBBAkDo...
..oDooffokDDDDDkkoFo....
...oDDoFFfoDDDkDooo.....
....oo.ooo.okFFFfo......
...........ooooo........
""")
BODY_D_P1 = rows("""
..oo..okkkDDDDDDkko.....
.oLDo.oLDkDDFFFFDDDo....
.oDo.oLDkDDFFFFFfkFFo...
.oDo.oDDkABBBBBBBAoffo..
..oDooFFoDDDDDDDkooo....
...oDDoffkDDkDDko.......
....oo.ooFFfkffo........
........ooooooo.........
""")
BODY_D_P2 = rows("""
..oo..okkkDDDDDDkko.....
.oLDo.oLDkDDFFFFDDDo....
.oDo.oFFkDDFFFFFfkDo....
.oDo.offkABBBBBBBAkDo...
..oDoooDDDDDDDDDkoFFo...
...oDDooDkDDDkDkoffo....
....oo..oFFfkffooo......
........ooooooo.........
""")
# monkey tail sway (passing frames): replaces cols 0-5 of the first 6 body rows
TAIL_D_SWAY = [".....", "..ooo", ".oLDo", ".oDo.", "..oDo", "...oD"]

BODY_U_IDLE = rows("""
..oo..oLkDDDDDDkDo......
.oLDooLDkDDDDDDkDDo.....
.oDo.oDDkABBBBBAkDDo....
.oDo.offoDDDDDDDkoffo...
..oDooookDDLDDDkooo.....
...oDDDDDkkokDDko.......
....ooooofFfoffFo.......
.........oooooooo.......
""")
BODY_U_C1 = rows("""
..oo..oLkDDDDDDkDo......
.oLDooFFkDDDDDDkDDo.....
.oDo.offABBBBBBAkDDo....
.oDo.ooookDDLDDDkoFFo...
..oDDDDDkkoDDDkkooffo...
...oooooFfFooookFFfo....
........oooo...oooo.....
""")
BODY_U_C2 = rows("""
..oo..oLkDDDDDDkDo......
.oLDooLDkDDDDDDkDFFo....
.oDo.oDDkABBBBBAoffo....
.oDo.offoDDDLDDkooo.....
..oDoffokDDDkDDko.......
...oDDDDDkoooFfFo.......
....oooooo...oooo.......
""")
BODY_U_P1 = rows("""
..oo..oLkDDDDDDkDo......
.oLDooLDkDDDDDDkDDo.....
.oDo.oDDkABBBBBAkFFo....
.oDo.offoDDDDDDDoffo....
..oDooookDDLDDkooo......
...oDDDDDkkDDDko........
....oooookFFkffo........
.........oooooo.........
""")
BODY_U_P2 = rows("""
..oo..oLkDDDDDDkDo......
.oLDooFFkDDDDDDkDDo.....
.oDo.offkABBBBBAkDDo....
.oDo.oooDDDDDDDDkoffo...
..oDooookDDLDDDkoffo....
...oDDDDDkkDDDkooo......
....oooookFFkffo........
.........oooooo.........
""")
# ---- roll: tuck and landing crouch (the head sinks into the shoulders) ----
CROUCH_D = rows("""
......okkkDDDDDDkko.....
..ooooFFkDDFFFFDkoFFo...
.oLDoffkABBBBBBBAkoffo..
.oDDDDokDDDDDDDDDkDo....
..oooooFFfoooooooFFFo...
.......oooo.....oooo....
""")
CROUCH_U = rows("""
..oo..oLkDDDDDDkDo......
.oLDooFFkDDDDDDkoFFo....
.oDDooffABBBBBBAkoffo...
..oDDDDkDDDDLDDDDDkDo...
...oooofFFooooooofFFo...
.......oooo......oooo...
""")
LAND_D = rows("""
.oo...okkkDDDDDDkko.....
oLDo.oFFkDDFFFFDkoFFo...
.oDDooffoABBBBBBAoffo...
..oooFFfookDDkooFFFo....
.....oooo.oooo.oooo.....
""")
LAND_U = rows("""
..oo..oLkDDDDDDkDo......
.oLDooFFkDDDDDDkoFFo....
.oDDDoffABBBBBBAkoffo...
..oooofFFookDDkoofFFo...
......oooo.oooo..oooo...
""")


def blank():
    return [["."] * 24 for _ in range(24)]


def paint(g, top, lines, left=0):
    for dy, line in enumerate(lines):
        for dx, ch in enumerate(line):
            if ch not in ". " and 0 <= top + dy < 24 and 0 <= left + dx < 24:
                g[top + dy][left + dx] = ch
    return g


def overlay(lines, patch, top=0):
    out = [list(r) for r in lines]
    for i, s in (patch.items() if isinstance(patch, dict) else enumerate(patch, top)):
        for x, ch in enumerate(s):
            out[i][x] = ch
    return ["".join(r) for r in out]


def compose(head, body, head_dx=0):
    """Body stands on the ground (its last row on row 22); the head sits on its first row."""
    g = blank()
    top = 23 - len(body)
    paint(g, top - len(head), head, head_dx)
    paint(g, top, body)
    return close_outline(g)


def crouch(head, body, sink, head_dx=0):
    g = blank()
    top = 23 - len(body)
    paint(g, top - len(head) + sink, head, head_dx)
    paint(g, top, body)
    return close_outline(g)


# ---- the tumble: a curled ball that turns clockwise; light stays upper-left ----
N = 22
C0 = (N - 1) / 2
R = 6.6


def disc(x, y, r=R):
    return (x - C0) ** 2 + (y - C0) ** 2 <= r * r


# features on and around the ball at rotation 0 (band on top, face lower right, feet tucked
# on the lower left, tail wrapped over the back). '.' = plain fur, ' ' = outside the ball.
BALL_FRONT = rows("""
....................
....................
....................
....................
.....CCCCCCCEG......
....ABBBBBBBEEB.....
.........FFFFFF.....
.........FFoFFo.....
.........FFFFFF.....
..........ffff......
....................
....................
...FF...............
...FFf..............
....................
....................
....................
....................
....................
....................
""")
BALL_BACK = rows("""
....................
....................
....................
....................
.....CCCCCCCCC......
....ABBBBBBBBBB.....
.....AB.............
......B.............
....................
....................
....................
....................
...FF...............
...FFf..............
....................
....................
....................
....................
....................
....................
""")
# the monkey tail: a curled tip poking out of the ball's left rim in frame 1, turning with the
# ball (top in frame 2, right in frame 3). "x" = fur, shaded by the ball's light.
TAIL_CURL = rows("""
.oo..
oxxo.
oxoxo
oxxxx
.oooo
""")
TAIL_CURL_AT = (1, 11)
# frame 2's tail, in cell coordinates (rows 5-10): an open hook rising from the ball's top-left,
# tip pointing up and right. "_" keeps the ball pixel; "." clears.
TAIL_TOP = rows("""
...............oo.......
...........ooooLDo......
..........oLLLDDo.......
.........oDDooooo.......
.........oDDkFFFo.......
_________oDDFF__________
""")
TAIL_TOP_TOP = 5


def rot(x, y, q):
    for _ in range(q):
        x, y = N - 1 - y, x
    return x, y


def ball(q, front):
    import math
    feat = {}
    src = BALL_FRONT if front else BALL_BACK
    for y, line in enumerate(src):
        for x, ch in enumerate(line):
            if ch != ".":
                feat[rot(x + 1, y + 1, q)] = ch  # feature grids are drawn 20x20, centred in N
    lo, hi = 0, 0

    def ang(x, y):
        a = math.degrees(math.atan2(y - C0, x - C0)) % 360
        return a if a >= lo % 360 or lo % 360 <= a else a

    def in_arc(x, y):
        a = (math.degrees(math.atan2(y - C0, x - C0)) - lo) % 360
        return a <= hi - lo

    def rr(x, y):
        return math.hypot(x - C0, y - C0)

    # the tail: a 2px-thick band just outside the ball, thinning to the tip
    def tail(x, y):
        return False
        a = (math.degrees(math.atan2(y - C0, x - C0)) - lo) % 360
        outer = 9.7 - 1.2 * (a / (hi - lo))
        return R - 0.6 < rr(x, y) <= outer

    def tail_t(x, y):
        return ((math.degrees(math.atan2(y - C0, x - C0)) - lo) % 360) / (hi - lo)

    inside = lambda x, y: 0 <= x < N and 0 <= y < N and (disc(x, y) or tail(x, y))
    g = [["."] * N for _ in range(N)]
    for y in range(N):
        for x in range(N):
            if not inside(x, y):
                continue
            edge = any(not inside(x + dx, y + dy) for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)))
            if edge:
                g[y][x] = "o"
                continue
            nx, ny = (x - C0) / R, (y - C0) / R
            light = -0.6 * nx - 0.8 * ny
            if tail(x, y) and rr(x, y) > R:
                if rr(x, y) <= R + 0.6 and tail_t(x, y) > 0.2:
                    g[y][x] = "o"  # the tip lifts off the ball
                else:
                    outer_edge = any(not inside(x + dx, y + dy) for dx in (-1, 0, 1) for dy in (-1, 0, 1))
                    if outer_edge:
                        g[y][x] = "L" if light > -0.4 else "D"
                    else:
                        g[y][x] = "k" if light < -0.4 else "D"
                continue
            c = feat.get((x, y), "D")
            if c == "D" and light > 0.5:
                c = "L"
            if light < -0.4:
                c = {"D": "k", "L": "D", "C": "B", "B": "A", "F": "f", "E": "E", "G": "E"}.get(c, c)
            g[y][x] = c
    stamp = {}
    for sy, line in enumerate(TAIL_CURL):
        for sx, ch in enumerate(line):
            if ch != ".":
                stamp[rot(TAIL_CURL_AT[0] + sx, TAIL_CURL_AT[1] + sy, q - 1)] = ch
    if q == 2:  # on top the rotated curl closes into a loop; TAIL_TOP is drawn on the cell instead
        stamp = {}
    for (x, y), ch in stamp.items():
        if ch == "o":
            if g[y][x] == ".":
                g[y][x] = "o"
            continue
        light = -0.6 * (x - C0) / R - 0.8 * (y - C0) / R
        upper = stamp.get((x, y - 1)) == "o" or stamp.get((x - 1, y)) == "o"
        g[y][x] = "L" if light > 0.3 and upper else ("k" if light < -0.4 else "D")
    cell = blank()
    bottom = max(y for y in range(N) for x in range(N) if g[y][x] != ".")
    right = max(x for y in range(N) for x in range(N) if g[y][x] != ".")
    top = 22 - bottom
    left = min(4, 22 - right)
    for y in range(N):
        for x in range(N):
            if g[y][x] != "." and 0 <= y + top < 24 and 0 <= x + left < 24:
                cell[y + top][x + left] = g[y][x]
    return cell


# dust kicked up behind the roll: grey puffs on the ground that grow, then fade
DUST = [
    {(3, 21): "E", (2, 22): "E", (3, 22): "E", (4, 22): "E"},
    {(2, 20): "E", (3, 20): "G", (1, 21): "E", (2, 21): "E", (3, 21): "E", (4, 21): "E", (6, 22): "E"},
    {(1, 20): "E", (2, 21): "E", (3, 21): "E"},
]


def hook_tail(g):
    for dy, line in enumerate(TAIL_TOP):
        for x, ch in enumerate(line):
            if ch != "_":
                g[TAIL_TOP_TOP + dy][x] = ch
    return g


def root_fix(g):
    """Frame 1: let the curl's root flow into the ball (no double outline)."""
    for x, y in ((9, 17), (9, 18)):
        if g[y][x] == "o":
            g[y][x] = "D"
    return g


def roll_frame(q, front, i):
    g = ball(q, front)
    if q == 2:
        # clear whatever the ball drew above its top rim (the rotated curl), then draw the hook
        for y in range(9):
            g[y] = ["."] * 24
        hook_tail(g)
    if q == 1:
        root_fix(g)
    return dust(close_outline(g), i)


def dust(g, i):
    for (x, y), ch in DUST[i].items():
        if g[y][x] == ".":
            g[y][x] = ch
    return g


def blink(head):
    """Closed eyes: the 2px eyes become a 2px lid line on the lower eye row."""
    h = [list(r) for r in head]
    for x in (15, 18):
        h[7][x] = "F"
        h[8][x - 1] = h[8][x] = "o"
    return ["".join(r) for r in h]


def close_outline(g):
    """Every fill pixel gets an outline on any side that touches the background."""
    g = [r[:] for r in g]
    holes = set()
    for y in range(24):
        for x in range(24):
            if g[y][x] in ".o":
                continue
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                X, Y = x + dx, y + dy
                if 0 <= X < 24 and 0 <= Y < 24 and g[Y][X] == ".":
                    holes.add((X, Y))
    for x, y in holes:
        g[y][x] = "o"
    return g


def dump(name, r, c, g):
    lines = ["".join(x) for x in g]
    first = next(i for i, l in enumerate(lines) if l.strip("."))
    last = max(i for i, l in enumerate(lines) if l.strip("."))
    return f"## {name} {r} {c}\n@{first}\n" + "\n".join(lines[first:last + 1]) + "\n"


def main():
    out = []
    # down-right
    hd, hd_up, hd_alt = HEAD_D, overlay(HEAD_D, TAILS_D_UP), overlay(HEAD_D, TAILS_D_ALT)
    idle = compose(hd, BODY_D_IDLE)
    out.append(dump("dIdle", 0, 0, idle))
    out.append(dump("dBlink", 0, 1, compose(blink(hd), BODY_D_IDLE)))
    sway = lambda b: overlay(b, TAIL_D_SWAY)
    out.append(dump("dWalk1", 1, 0, compose(hd_up, BODY_D_C1)))
    out.append(dump("dWalk2", 1, 1, compose(hd_alt, sway(BODY_D_P1))))
    out.append(dump("dWalk3", 1, 2, compose(hd_up, BODY_D_C2)))
    out.append(dump("dWalk4", 1, 3, compose(hd_alt, sway(BODY_D_P2))))
    out.append(dump("dTuck", 2, 0, crouch(hd_alt, CROUCH_D, 2, 1)))
    for i, q in enumerate((1, 2, 3)):
        out.append(dump(f"dRoll{i + 1}", 2, i + 1, roll_frame(q, True, i)))
    out.append(dump("dLand", 2, 4, crouch(hd_up, LAND_D, 1)))
    # up-right
    hu = HEAD_U
    HEAD_U_ALT = overlay(HEAD_U, TAILS_U_ALT)
    out.append(dump("uIdle", 3, 0, compose(hu, BODY_U_IDLE)))
    out.append(dump("uWalk1", 4, 0, compose(hu, BODY_U_C1)))
    out.append(dump("uWalk2", 4, 1, compose(HEAD_U_ALT, sway(BODY_U_P1))))
    out.append(dump("uWalk3", 4, 2, compose(hu, BODY_U_C2)))
    out.append(dump("uWalk4", 4, 3, compose(HEAD_U_ALT, sway(BODY_U_P2))))
    out.append(dump("uTuck", 5, 0, crouch(hu, CROUCH_U, 2, 1)))
    for i, q in enumerate((1, 2, 3)):
        out.append(dump(f"uRoll{i + 1}", 5, i + 1, roll_frame(q, False, i)))
    out.append(dump("uLand", 5, 4, crouch(hu, LAND_U, 1)))
    path = Path(__file__).with_name("sprite-player-diag.frames.txt")
    path.write_text(HEADER + "\n" + PALETTE + "---\n" + "".join(out))


if __name__ == "__main__":
    main()
