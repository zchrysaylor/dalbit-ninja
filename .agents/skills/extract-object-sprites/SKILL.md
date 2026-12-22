---
name: extract-object-sprites
description: >-
  Extracts individual prop/object sprites from a multi-object asset sheet or tileset into
  Joseon-Apollo-themed `.aseprite` and `.png` files under `art/sprites/objects/`, then regenerates the
  HTML object gallery. Use when the user asks to slice, extract, or convert an asset sheet or
  tileset page into individual object sprites.
---

# Extract Object Sprites

Converts a multi-object sprite sheet or tileset PNG into individual Joseon-Apollo-paletted `.aseprite`
sources and exported `.png` sprites under `art/sprites/objects/`, then updates the HTML object
preview gallery.

Read `art/apollo-joseon-64.gpl` before starting.

## 1. Confirm Prefix & Scope Before Writing Files

- **Never assume `ninja-` or any other pack prefix.**
- If the user did not specify a filename prefix in their prompt (e.g. `ninja-`, `dungeon-`, or no
  prefix for custom art), ask them before generating output files.
- Use lowercase kebab-case filenames: `<prefix><descriptive-name>.{aseprite,png}` (or
  `<descriptive-name>.{aseprite,png}` when no prefix is wanted).
- Check `art/sprites/objects/` for naming collisions before writing; ask how to handle any overlap.

## 2. Sizing & Alignment Rules

Measure each object's tight non-transparent bounding box `(bw, bh)` after cropping it from the sheet:

- **Canvas dimensions**:
  - Use `24x24` by default whenever `bw <= 24` and `bh <= 24`.
  - If an axis exceeds `24` pixels, round that axis up to the next 16px tile multiple:
    `ceil(dim / 16) * 16` (e.g. `24x32`, `32x24`, `32x32`, `48x24`, `48x48`, `64x64`, or larger
    16px multiples if an object exceeds 64px).
- **Placement inside the canvas**:
  - **Horizontally centered**: `x = floor((canvasW - bw) / 2)`.
  - **1-pixel bottom buffer**: `y = canvasH - bh - 1` whenever `bh < canvasH`. If `bh == canvasH`
    (e.g. a 24px-tall sprite in a 24x24 canvas), place at `y = 0` so no pixels are clipped.

## 3. Inspect & Segment the Source Sheet

1. Render a zoomed grid overlay (4x-6x nearest-neighbor with 16px tile lines and col/row labels) in
   the conversation scratch directory and inspect it visually with `read_file`.
2. Catalog every distinct object with its crop rectangle `(x, y, w, h)` and descriptive name.
   - Do not rely blindly on connected components: adjacent props frequently touch across 16px tile
     boundaries (e.g. furniture rows, shelves, fences, rugs). Verify multi-tile boundaries visually.
3. Verify **100% coverage** of the intended sheet area before proceeding:
   - Zero overlapping crop rectangles.
   - Zero missed non-transparent pixels (unless the user explicitly excluded part of the sheet).

## 4. Recolor to Joseon-Apollo Palette (OKLab)

1. Load all 64 colors from `art/apollo-joseon-64.gpl`.
2. Remap each sprite's source colors to the Joseon-Apollo palette using **OKLab** perceptual
   distance (never raw RGB).
3. Resolve collisions **per sprite** with 1-to-1 assignment (minimum-weight matching) so two
   distinct source colors in the same sprite never collapse onto one Joseon-Apollo color and lose
   contrast.
4. Render a side-by-side contact sheet (**Original vs. Joseon-Apollo**) of all extracted sprites in
   the scratch directory and inspect it visually before creating `.aseprite` files.
   - Watch for collision-induced ramp breaks or hue drift (e.g. cool stone greys pushed into brown,
     warm straw highlights drifting greenish, or crimson shadows turning muddy brown).
   - Apply targeted Joseon-Apollo ramp overrides where needed and re-verify the comparison image.

## 5. Generate `.aseprite` Sources & Export `.png` Files

Always author through the `aseprite` MCP so every `.png` is exported from its paired `.aseprite`
source (never ship PNG-only edits):

1. Create one blank pre-paletted template `.aseprite` per unique canvas size needed (in scratch)
   using `create_canvas` + `set_palette` with all 64 colors from `art/apollo-joseon-64.gpl`.
2. Copy the matching template to `art/sprites/objects/<name>.aseprite` for each sprite.
3. For each sprite (sequentially per file so no file is written concurrently):
   - `import_image_as_layer` onto `Layer 1` at `(0, 0)` from the verified Joseon-Apollo preview PNG.
   - `export_sprite` to `art/sprites/objects/<name>.png`.
   - `get_color_stats` to confirm palette discipline.
4. For large sheets (~20+ sprites), fan out step 3 across parallel batches using `run_workflow`
   (splitting sprites into disjoint batches so workers never touch the same file).

## 6. Verify Output & Regenerate Gallery

1. Run a programmatic audit over all generated files in `art/sprites/objects/`:
   - Every sprite has both `<name>.aseprite` and `<name>.png`.
   - Every exported PNG has the exact expected canvas dimensions and alignment (horizontally
     centered, 1px bottom buffer or `y = 0` when `bh == canvasH`).
   - **0 out-of-palette pixels** against `art/apollo-joseon-64.gpl`.
2. Spot-check `get_sprite_info` and `get_palette` on representative `.aseprite` files across canvas
   sizes to confirm single-layer RGB structure and the 64-color Joseon-Apollo palette.
3. Render and visually inspect a final contact sheet built directly from the exported PNGs in
   `art/sprites/objects/`.
4. Update and regenerate the HTML preview gallery:
   - If a new pack prefix is introduced that does not yet have a filter button in
     `dev/objectsGallery.lua`, update `dev/objectsGallery.lua` to add a dedicated filter pill for
     that prefix (keeping `All`, `Custom` for unprefixed sprites, and one pill per pack prefix),
     and run `luac -p dev/objectsGallery.lua`.
   - Regenerate `dev/out/objects-gallery.html`:
     ```bash
     lua dev/objectsGallery.lua
     ```
5. Do **not** launch `love . --scenario ...` for newly extracted sprites that are not yet wired into
   `src/deps.lua` or maps.
