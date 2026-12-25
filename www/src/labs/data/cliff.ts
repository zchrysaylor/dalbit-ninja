import type { SortEntry, TileRecord } from "./types";

/** Sorted static tiles around the clay and stone border. */
export const CLIFF_TILES: readonly TileRecord[] = [
  [112,24,"cap.clay","capNE"], [96,24,"cap.clay","capN"], [80,24,"cap.clay","capN"], [64,24,"cap.clay","capNW"], [176,0,"cap.stone","capNE"],
  [160,0,"cap.stone","capN"], [144,0,"cap.stone","capN"], [128,0,"cap.stone","capNW"], [112,40,"cap.clay","capE"], [96,40,"cap.clay","capX"],
  [80,40,"cap.clay","capX"], [64,40,"cap.clay","capW"], [176,16,"cap.stone","capE"], [160,16,"cap.stone","capX"], [144,16,"cap.stone","capX"],
  [128,16,"cap.stone","capW"], [112,56,"cap.clay","capE"], [96,56,"cap.clay","capX"], [80,56,"cap.clay","capX"], [64,56,"cap.clay","capW"],
  [176,32,"cap.stone","capE"], [160,32,"cap.stone","capX"], [144,32,"cap.stone","capX"], [128,32,"cap.stone","capW"], [112,72,"cap.clay","capE"],
  [96,72,"cap.clay","capX"], [80,72,"cap.clay","capX"], [64,72,"cap.clay","capW"], [176,48,"cap.stone","capE"], [160,48,"cap.stone","capX"],
  [144,48,"cap.stone","capX"], [128,48,"cap.stone","capW"], [112,88,"cap.clay","capE"], [96,88,"cap.clay","capX"], [80,88,"cap.clay","capX"],
  [64,88,"cap.clay","capW"], [176,64,"cap.stone","capE"], [160,64,"cap.stone","capX"], [144,64,"cap.stone","capX"], [128,64,"cap.stone","capW"],
  [112,104,"cap.clay","capE"], [96,104,"cap.clay","capX"], [80,104,"cap.clay","capX"], [64,104,"cap.clay","capW"], [176,80,"cap.stone","capE"],
  [160,80,"cap.stone","capX"], [144,80,"cap.stone","capX"], [128,80,"cap.stone","capW"], [112,104,"sticker.detail","flowers"], [112,120,"cap.clay","capE"],
  [96,120,"cap.clay","capX"], [80,120,"cap.clay","capX"], [64,120,"cap.clay","capW"], [176,96,"cap.stone","capE"], [160,96,"cap.stone","capX"],
  [144,96,"cap.stone","capX"], [128,96,"cap.stone","capW"], [112,144,"wall.clay","wallBE"], [96,144,"wall.clay","wallBX"], [80,144,"wall.clay","wallBX"],
  [64,144,"wall.clay","wallBW"], [176,144,"wall.stone","wallBE"], [176,128,"wall.stone","wallE"], [160,144,"wall.stone","wallBX"], [160,128,"wall.stone","wallX"],
  [144,144,"wall.stone","wallBX"], [144,128,"wall.stone","wallX"], [128,144,"wall.stone","wallBW"], [128,128,"wall.stone","wallW"], [112,136,"cap.clay","capSE"],
  [96,136,"cap.clay","capS"], [80,136,"cap.clay","capS"], [64,136,"cap.clay","capSW"], [176,112,"cap.stone","capSE"], [160,112,"cap.stone","capS"],
  [144,112,"cap.stone","capS"], [128,112,"cap.stone","capSW"],
];

/** Player X of the first entry in `SORT_FRAMES`. */
export const FIRST_FRAME_X = 116;

/** Selected depth-sorter entries for player x = 116 to 120, one frame per pixel. */
export const SORT_FRAMES: readonly (readonly SortEntry[])[] = [
  [[41,"capE",128,128,""],[49,"flowers",128,128,""],[57,"capW",144,144,""],[78,"shadow",160.001,124,"support"],[79,"vessel",160.001,124,"support"]],
  [[41,"capE",128,128,""],[49,"flowers",128,128,""],[57,"capW",144,144,""],[78,"shadow",160.001,124,"support"],[79,"vessel",160.001,124,"support"]],
  [[41,"capE",128,128,""],[49,"flowers",128,128,""],[57,"capW",144,144,""],[78,"shadow",160.001,124,"support"],[79,"vessel",160.001,124,"support"]],
  [[41,"capE",128,128,""],[49,"flowers",128,128,""],[50,"shadow",143.9995,124,"support"],[51,"vessel",143.9995,124,"behind"],[59,"capW",144,144,""]],
  [[41,"capE",128,128,""],[49,"flowers",128,128,""],[50,"shadow",143.9995,124,"support"],[51,"vessel",143.9995,124,"behind"],[59,"capW",144,144,""]],
];
