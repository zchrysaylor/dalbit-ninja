#!/usr/bin/env python3
"""Deterministic art & palette verification for Dalbit Ninja.

Checks:
1. All PNGs under art/sprites/, art/tiles/, art/ui/ use lowercase kebab-case names.
2. Every non-legacy PNG has a paired .aseprite source beside it.
3. Every non-legacy PNG uses only the 46 colors in art/apollo.gpl (0 out-of-palette pixels).
4. Every GTheme.colors entry in src/graphics/theme.lua uses an exact Apollo color with a matching hex comment.
"""

from __future__ import annotations

import os
import re
import sys
from PIL import Image

PALETTE_PATH = "art/apollo.gpl"
THEME_PATH = "src/graphics/theme.lua"
ART_ROOTS = ("art/sprites", "art/tiles", "art/ui")

# Untouched third-party PNG-only assets; on first edit they must gain a paired .aseprite and move to Apollo.
LEGACY_PNG_ONLY_ALLOWLIST = {
    "art/sprites/frog.png",
    "art/sprites/monkey.png",
    "art/sprites/player-diag.png",
    "art/sprites/player.png",
    "art/sprites/shuriken.png",
    "art/tiles/bed.png",
    "art/tiles/elements.png",
    "art/tiles/house.png",
    "art/tiles/relief.png",
}

KEBAB_PNG_RE = re.compile(r"^[a-z0-9]+(-[a-z0-9]+)*\.png$")


def load_apollo_palette(path: str) -> set[tuple[int, int, int]]:
    colors: set[tuple[int, int, int]] = set()
    with open(path, "r", encoding="utf-8") as f:
        for line in f:
            m = re.match(r"^\s*(\d+)\s+(\d+)\s+(\d+)", line)
            if m:
                colors.add((int(m.group(1)), int(m.group(2)), int(m.group(3))))
    if not colors:
        raise RuntimeError(f"No colors parsed from {path}")
    return colors


def check_art_assets(palette: set[tuple[int, int, int]]) -> tuple[list[str], int]:
    errors: list[str] = []
    checked = 0

    for root in ART_ROOTS:
        if not os.path.isdir(root):
            continue
        for dirpath, _, filenames in os.walk(root):
            for fn in sorted(filenames):
                if not fn.endswith(".png"):
                    continue
                rel = os.path.join(dirpath, fn).replace("\\", "/")
                checked += 1

                if not KEBAB_PNG_RE.match(fn):
                    errors.append(f"{rel}: filename must be lowercase kebab-case")

                ase_path = rel[:-4] + ".aseprite"
                has_ase = os.path.isfile(ase_path)
                is_legacy = rel in LEGACY_PNG_ONLY_ALLOWLIST

                if is_legacy and has_ase:
                    errors.append(
                        f"{rel}: has paired .aseprite now; remove from LEGACY_PNG_ONLY_ALLOWLIST in dev/check_art.py"
                    )
                if not is_legacy and not has_ase:
                    errors.append(f"{rel}: missing paired {ase_path}")

                if not is_legacy or has_ase:
                    im = Image.open(rel).convert("RGBA")
                    bad_colors: set[tuple[int, int, int]] = set()
                    for r, g, b, a in im.get_flattened_data():
                        if a > 0 and (r, g, b) not in palette:
                            bad_colors.add((r, g, b))
                    if bad_colors:
                        sample = ", ".join(f"#{r:02x}{g:02x}{b:02x}" for r, g, b in sorted(bad_colors)[:5])
                        errors.append(f"{rel}: {len(bad_colors)} out-of-palette color(s): {sample}")

    return errors, checked


def check_theme_colors(palette: set[tuple[int, int, int]]) -> tuple[list[str], int]:
    errors: list[str] = []
    checked = 0
    with open(THEME_PATH, "r", encoding="utf-8") as f:
        lines = f.readlines()

    in_colors = False
    for idx, line in enumerate(lines, start=1):
        if re.match(r"^\s*theme\.colors\s*=\s*\{", line):
            in_colors = True
            continue
        if in_colors:
            if re.match(r"^\s*\}", line):
                break
            stripped = line.strip()
            if not stripped or stripped.startswith("--"):
                continue
            checked += 1
            m = re.match(
                r"^([A-Za-z0-9_]+)\s*=\s*rgb\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)(?:\s*,\s*[0-9.]+)?\s*\)\s*,?\s*--\s*#([0-9a-fA-F]{6})\s*$",
                stripped,
            )
            if not m:
                errors.append(
                    f"{THEME_PATH}:{idx}: GTheme.colors entry must use rgb(r, g, b[, a]) with a '-- #rrggbb' Apollo hex comment"
                )
                continue
            name, r_s, g_s, b_s, hex_s = m.groups()
            rgb = (int(r_s), int(g_s), int(b_s))
            expected_hex = f"{rgb[0]:02x}{rgb[1]:02x}{rgb[2]:02x}"
            if rgb not in palette:
                errors.append(f"{THEME_PATH}:{idx}: color '{name}' rgb{rgb} (#{expected_hex}) is not in {PALETTE_PATH}")
            elif hex_s.lower() != expected_hex:
                errors.append(
                    f"{THEME_PATH}:{idx}: color '{name}' comment #{hex_s} does not match rgb{rgb} (#{expected_hex})"
                )

    if checked == 0:
        errors.append(f"{THEME_PATH}: could not parse theme.colors block")
    return errors, checked


def main() -> int:
    palette = load_apollo_palette(PALETTE_PATH)
    art_errors, art_count = check_art_assets(palette)
    theme_errors, theme_count = check_theme_colors(palette)
    all_errors = art_errors + theme_errors

    if all_errors:
        for err in all_errors:
            print(f"ART FAIL: {err}", file=sys.stderr)
        print(f"\ndev/check_art.py: {len(all_errors)} error(s) found.", file=sys.stderr)
        return 1

    print(
        f"dev/check_art.py: OK ({art_count} PNGs, {theme_count} GTheme colors verified against {len(palette)}-color Apollo palette)"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
