# Giwa houses · 기와집

These village buildings use the [64-color Apollo + Joseon palette](../../apollo-joseon-64.gpl) on a **16 × 16 px** grid. Each sheet has a layered Aseprite source with named slices. The smallest house matches the 64 × 48 px footprint of the houses in `Backgrounds/Tilesets/TilesetHouse.png` from [Ninja Adventure by Pixel-boy and AAA](https://pixel-boy.itch.io/ninja-adventure-asset-pack).

## Place a house and room

Use the **one-based** upper-left cell of each rectangle. `c5r1` means column 5, row 1. Sizes are in tiles. The door column is relative to the left edge of the building, counting from 1.

| Building | Size | Closed | Open | Door column | Interior | Room origin |
| --- | --- | --- | --- | --- | --- | --- |
| Byeoldang 별당 · annex | 4 × 3 | `c1r1` | `c1r8` | 2 | Guest room | `c1r1` |
| Bueok 부엌 · kitchen | 5 × 3 | `c5r1` | `c5r8` | 4 | Kitchen | `c10r1` |
| Daecheong 대청 · hall | 5 × 3 | `c10r1` | `c10r8` | 3 | Open hall | `c19r1` |
| Sarangchae 사랑채 · scholar’s quarters | 7 × 4 | `c1r4` | `c1r11` | 4 | Sarangbang 사랑방 · study | `c1r8` |
| Anchae 안채 · inner quarters | 7 × 4 | `c8r4` | `c8r11` | 3 | Anbang 안방 · main room | `c10r8` |
| Optional workshop | | | | | Weaving room | `c19r8` |

- [Exteriors](joseon-giwa-exteriors.png) use `tiles.giwaExteriors`. Add seven to the source row to open the door without moving the building. Hide **Household** in [Aseprite](joseon-giwa-exteriors.aseprite) to remove signs, pots and other accessories.
- [Interiors](joseon-giwa-interiors.png) use `tiles.giwaInteriors`. Each room is **9 × 7** with its entrance in column 5 on the south wall. Local pixel (72, 91) is a clear spot just inside the entrance. For an empty room, hide all layers above **Architecture** in [Aseprite](joseon-giwa-interiors.aseprite).
- The atlas supplies artwork. Set barriers, room transitions and draw order on the destination map. The doors are two static poses.

## Soft exteriors

[joseon-giwa-exteriors-soft.png](joseon-giwa-exteriors-soft.png) (`tiles.giwaExteriorsSoft`, [source](joseon-giwa-exteriors-soft.aseprite)) redraws the village in the proportions of the Ninja Adventure houses: a tall roof seen from above, straight eaves, a wall one tile high, lit side faces, rounded feet and no black line at the ground. See the [comparison](../../reference/giwa/studies/soft-lineup.png).

The first five buildings keep the footprints, cells and door columns in the table above, so a map can swap `tiles.giwaExteriors` for `tiles.giwaExteriorsSoft`. The one difference is the Anchae door, which now ends at the bottom of the building’s third row instead of partway into the fourth. Check its warp and barriers after a swap.

| New building | Size | Closed | Open | Door column |
| --- | --- | --- | --- | --- |
| Choga 초가 · thatched cottage | 4 × 3 | `c1r15` | `c1r22` | 2 |
| Jumak 주막 · tavern | 5 × 3 | `c5r15` | `c5r22` | 3 |
| Yakbang 약방 · herbalist | 5 × 3 | `c10r15` | `c10r22` | 2 |
| Wolgung 월궁 · moon palace | 7 × 4 | `c1r18` | `c1r25` | 4 |
| Jeongja 정자 · pavilion | 4 × 4 | `c8r18` | `c8r25` | None. Blinds down or up; the steps span columns 2–3 |
| Mullebang-gan 물레방앗간 · watermill | 3 × 4 | `c12r18` | `c12r25` | 2 |

Add seven to the source row to open a door, as on the original sheet. Hide **Household** to remove signs, animals, pots, awnings, the kitchen chimney and the mill wheel.

## Build a courtyard

Use [joseon-giwa-courtyard.png](joseon-giwa-courtyard.png) with `tiles.giwaCourtyard`. Select whole named slices in [joseon-giwa-courtyard.aseprite](joseon-giwa-courtyard.aseprite).

| Rows | Pieces |
| --- | --- |
| 1–3 | Raised gate, 5 × 3, at columns 1 and 6. Side gate, 2 × 3, at columns 11 and 13. Closed comes first. Align the gate bottom with the wall bottom and leave a gap in the wall for the entire gate. |
| 4–5 | Corners NW, NE, SW, SE in columns 1–4. End caps in 5 and 10. Repeat 6–9 for horizontal walls. Stack `c11r4` vertically and end a free run with `c11r5`. The jar terrace starts at `c12r4`. |
| 6–7 | Well, drying rack, wood shed and azalea, each 2 × 2. Columns 9–14 hold small props and stepping stones. |
| 8–10 | Custom house. Take columns 1–2 and 13–14 as the left and right ends. Insert any number of full-height, one-column bays between them. |

For example, columns **1, 2, 4, 6, 5, 13, 14** make a seven-tile house with a window, door and lattice. Swap column 6 for 7 to open it. Columns 3 and 8–12 offer plaster, plank door, shutters, railing, blind and vent.

## Furnish a custom room

Use [joseon-giwa-interior-kit.png](joseon-giwa-interior-kit.png) with `tiles.giwaInteriorKit`. The [source](joseon-giwa-interior-kit.aseprite) contains 84 slices.

1. Make a two-tile-high back wall with the corners in columns 1 and 8 of rows 1–2. Insert panels between them. The five-tile-wide garden view starts at `c11r3`.
2. Repeat `c1r3` and `c2r3` down the sides. Finish the south edge with the two corners, beam and threshold in columns 3–6 of row 3. Fill only **inside** this frame. The trim already covers the edges.
3. Use columns 7–10 of rows 3–4 for paper, joined boards, pine or packed earth. Row 4 also has pale paper, reed matting and floor seams.
4. Add screens and storage from rows 5–6, bedding and low tables from 7–8, hearth and loom from 9–10, then small objects from 11–12.

## Visual references

The shapes and colors are stylized for the game. The photographs informed the drawing and are not part of the tiles.

- [Chunghyodang and Ogyeonjeongsa in Andong](https://webzine.tourandong.com/coding/newsView.aspx?section=7&seq=1616) and [Yeoyudang](https://commons.wikimedia.org/wiki/File:Yeoyudang2.jpg) informed the swept ridges, pale tile ends, raised porches and timber bays.
- [Namsangol rooms](https://lefildelottie.com/blog/seoul-jour-3-namsan-et-myeong-dong) and its [jar terrace](https://commons.wikimedia.org/wiki/File:Namsangol_Hanok_Village_20240409_024.jpg) informed the screens, quilts and onggi.
- The [traditional kitchen](https://commons.wikimedia.org/wiki/File:Korean_traditional_kitchen-01.jpg) and [UNESCO’s Hansan ramie weaving photographs](https://ich.unesco.org/en/13-representative-list-00411?id=00453&include=slideshow_inc.php) informed the hearth and loom.
