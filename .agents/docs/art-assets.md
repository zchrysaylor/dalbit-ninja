# Art Assets

Draw and edit art in Aseprite through the aseprite MCP.

## Folder Layout & Naming

Art is grouped by type under `art/`:

- `art/sprites/`: anything a `Vessel` or weapon draws (characters, props, projectiles).
- `art/tiles/`: tileset sheets registered in `src/realm/TileAtlas.lua` for custom `MapData` rooms.
- `art/ui/<theme>/`: UI theme pieces, one folder per theme (`UI_ART_DIR` in `src/deps.lua` picks the active theme, so a reskin is a new folder with identical filenames plus a one-line change).

Use lowercase kebab-case filenames and drop anything the folder already implies (`ui/wood/button-hover.png`, not `ninja-theme-wood-button-hover.png`). State variants use suffixes: `-hover`, `-pressed`, `-disabled`.

## Aseprite Sources & Sprite Sheets

- Every asset you create or edit has `<name>.aseprite` beside `<name>.png` with the same base name; commit both.
- Always edit the `.aseprite` source and re-export over the PNG — never edit only the PNG.
- PNG-only assets (third-party packs) stay PNG-only until first edited; on first edit, create a same-size canvas, import the PNG, save `<name>.aseprite` beside it, and work from there.
- The game loads only PNGs (the distributable zip excludes `*.aseprite`).
- Keep sprite sheet frame grids matching the frame size passed by each scantling (or `Realm` for the player) and the rows/columns read in `createAnimations`. Change sheet dimensions or layout only together with that code.

## Apollo Palette

All new and edited art uses only the Apollo palette (`art/apollo.gpl`):

- Set it on every `.aseprite` file (`set_palette`).
- After each pass, run `get_color_stats` to verify no out-of-palette colors remain.
- When recoloring existing art, map each color to its nearest Apollo color by perceived difference (OKLab, not raw RGB). If two colors in one image would map to the same Apollo color, assign one the next-nearest to preserve contrast.
- Colors drawn in code (`GTheme.colors` in `src/graphics/theme.lua`) also come from Apollo; note each hex value in a comment.

## Wiring & Verification

- Load new images into `GArt` in `src/deps.lua` (UI pieces via `UI_ART_DIR`).
- Custom maps reference semantic tileset/tile IDs registered in `src/realm/TileAtlas.lua` (backed by `GArt` entries in `src/deps.lua`).
- After changing a game-loaded asset (something wired into `GArt` or a map), run the matching scenario (`menu` for UI, `combat` for player/enemies) and inspect the screenshots in `dev/out/<scenario>/`. For drafts, reference canvases, or other unloaded art files, verify the canvas/export directly and do not launch the game.
