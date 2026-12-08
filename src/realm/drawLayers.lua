---Authoritative draw-layer priorities and height-aware sort rules for custom tilemaps.
---
---Rendering pipeline (3 passes):
---  1. Flat ground pass: height-0 ground fill, flat ground layer, height-0 dual-grid terrain,
---     and height-0 stickers (static SpriteBatches).
---  2. Merged Y-sorted pass: single deterministic stream of elevated tiles, elevated terrain,
---     elevated stickers, platform decks, Vessels, shadows, proxy overhang shadows, and overhangs.
---     Sorted by `(effectiveSortY, depthSortY, typePriority, tilesetOrder, sortY, drawId)`:
---       - Support bump: entries sitting on a supporting cluster `C` bump `effectiveSortY` to
---         `clusterMax[C] + SUPPORT_BUMP_EPS` so they draw after `C` while sorting against each
---         other by ground-plane `depthSortY`.
---       - Cliff column rules: dynamic sprites overlapping a taller cluster's column run are
---         nudged behind (`first - CLIFF_RULE_EPS`) or in front (`last + CLIFF_RULE_EPS`),
---         recording a `coverEffY`/`coverDepthY` ceiling when forced behind a cliff.
---       - Platform deck pass: decks (bridges) sort after actors underneath their footprint and
---         before actors on/above their deck (with `PLATFORM_DECK_MARGIN_PX` edge allowance),
---         respecting any cliff-cover ceiling.
---       - Pairwise dynamic overlap pass: resolves overlapping dynamic bodies ordered by
---         `(sortY, typePriority)` while obeying the cliff-cover veto.
---       - Primary shadow clamp: ensures a Vessel's own shadow never draws in front of its owner.
---  3. Overhead pass: flat overhead layer (static SpriteBatches drawn above everything).

---@class drawLayers
local drawLayers = {}

---Small `effectiveSortY` offset placing actors and stacked blocks immediately after their support cluster.
drawLayers.SUPPORT_BUMP_EPS = 0.001

---Small sort nudge separating cliff-occluded or pairwise-ordered dynamic entries without crossing tile rows.
drawLayers.CLIFF_RULE_EPS = 0.0005

---Horizontal/vertical margin (px) around a platform deck where on-deck actors stay ordered above the deck.
drawLayers.PLATFORM_DECK_MARGIN_PX = 6

---Secondary `depthSortY` forcing flat surface decals (elevated stickers) below actors/stacked blocks on the same plateau.
drawLayers.DECAL_DEPTH_SORT_Y = -math.huge

---Ordered tie-break priorities (`typePriority`) within equal `(effectiveSortY, depthSortY)`.
drawLayers.PRIORITY = {
    GROUND = 0,
    CAP_BACKING = 0.005,
    -- Compressed underlay terrain sits strictly between CAP_BACKING (0.005) and WALL (0.01).
    TERRAIN_UNDERLAY = {
        floor = 0.00575,
        grit = 0.00675,
        turf = 0.00775,
        accent = 0.00875,
    },
    WALL = 0.01,
    WALL_SEAM = 0.05,
    CAP = 0.10,
    TOP_SEAM = 0.105,
    TERRAIN = {
        floor = 0.11,
        grit = 0.12,
        turf = 0.13,
        accent = 0.14,
    },
    STICKER = 0.15,
    PROXY_SHADOW = 0.49,
    SHADOW = 0.50,
    PLATFORM = 1.50,
    HUSK = 2.00,
    OVERHANG = 2.00,
    VESSEL = 3.00,
    PREVIEW = 4.00,
}

return drawLayers
