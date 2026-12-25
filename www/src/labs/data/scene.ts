import type { TileRecord } from "./types";

/** Compiled tiles and block footprints of the canyon in the navigation scenario. */
export const SCENE: {
  readonly flat: readonly TileRecord[];
  readonly tiles: readonly TileRecord[];
  readonly groups: readonly (readonly [type: string, apex: number, cells: readonly (readonly [number, number])[]])[];
} = {
  flat: [
    [112,32,"terrain.dirt","groundSE"], [128,32,"terrain.dirt","groundS"], [144,32,"terrain.dirt","groundSW"], [112,48,"terrain.dirt","groundE"],
    [128,48,"terrain.dirt","groundX"], [144,48,"terrain.dirt","groundW"], [112,64,"terrain.dirt","groundE"], [128,64,"terrain.dirt","groundX"],
    [144,64,"terrain.dirt","groundW"], [112,80,"terrain.dirt","groundE"], [128,80,"terrain.dirt","groundX"], [144,80,"terrain.dirt","groundW"],
    [112,96,"terrain.dirt","groundE"], [128,96,"terrain.dirt","groundX"], [144,96,"terrain.dirt","groundW"], [112,112,"terrain.dirt","groundE"],
    [128,112,"terrain.dirt","groundX"], [144,112,"terrain.dirt","groundW"], [112,128,"terrain.dirt","groundE"], [128,128,"terrain.dirt","groundX"],
    [144,128,"terrain.dirt","groundW"], [112,144,"terrain.dirt","groundE"], [128,144,"terrain.dirt","groundX"], [144,144,"terrain.dirt","groundW"],
    [112,160,"terrain.dirt","groundE"], [128,160,"terrain.dirt","groundX"], [144,160,"terrain.dirt","groundW"], [112,176,"terrain.dirt","groundNE"],
    [128,176,"terrain.dirt","groundN"], [144,176,"terrain.dirt","groundNW"],
  ],
  tiles: [
    [224,16,"cap.sod","capNE"], [208,16,"cap.sod","capN"], [192,16,"cap.sod","capN"], [176,16,"cap.sod","capN"], [160,16,"cap.sod","capNW"],
    [96,16,"cap.sod","capNE"], [80,16,"cap.sod","capN"], [64,16,"cap.sod","capN"], [48,16,"cap.sod","capN"], [32,16,"cap.sod","capNW"], [304,16,"cap.stone","capNE"],
    [288,16,"cap.stone","capN"], [272,16,"cap.stone","capNW"], [224,32,"cap.sod","capE"], [208,32,"cap.sod","capX"], [192,32,"cap.sod","capX"],
    [176,32,"cap.sod","capX"], [160,32,"cap.sod","capW"], [96,32,"cap.sod","capE"], [80,32,"cap.sod","capX"], [64,32,"cap.sod","capX"], [48,32,"cap.sod","capX"],
    [32,32,"cap.sod","capW"], [304,32,"cap.stone","capE"], [288,32,"cap.stone","capX"], [272,32,"cap.stone","capW"], [304,80,"wall.stone","wallBE"],
    [304,64,"wall.stone","wallE"], [288,80,"wall.stone","wallBX"], [288,64,"wall.stone","wallX"], [272,80,"wall.stone","wallBW"], [272,64,"wall.stone","wallW"],
    [224,48,"cap.sod","capE"], [208,48,"cap.sod","capX"], [192,48,"cap.sod","capX"], [176,48,"cap.sod","capX"], [160,48,"cap.sod","capW"], [96,48,"cap.sod","capE"],
    [80,48,"cap.sod","capX"], [64,48,"cap.sod","capX"], [48,48,"cap.sod","capX"], [32,48,"cap.sod","capW"], [304,48,"cap.stone","capSE"], [288,48,"cap.stone","capS"],
    [272,48,"cap.stone","capSW"], [192,36,"sticker.detail","tuft2"], [48,44,"sticker.detail","flowers"], [224,64,"cap.sod","capE"], [208,64,"cap.sod","capX"],
    [192,64,"cap.sod","capX"], [176,64,"cap.sod","capX"], [160,64,"cap.sod","capW"], [96,64,"cap.sod","capE"], [80,64,"cap.sod","capX"], [64,64,"cap.sod","capX"],
    [48,64,"cap.sod","capX"], [32,64,"cap.sod","capW"], [224,112,"wall.clay","wallBE"], [224,96,"wall.clay","wallE"], [224,92,"wall.clay","wallTE"],
    [208,112,"wall.clay","wallBX"], [208,96,"wall.clay","wallX"], [208,92,"wall.clay","wallTX"], [192,112,"wall.clay","wallBX"], [192,96,"wall.clay","wallX"],
    [192,92,"wall.clay","wallTX"], [176,112,"wall.clay","wallBX"], [176,96,"wall.clay","wallX"], [176,92,"wall.clay","wallTX"], [160,112,"wall.clay","wallBW"],
    [160,96,"wall.clay","wallW"], [160,92,"wall.clay","wallTW"], [96,92,"wall.clay","wallMBE"], [80,92,"wall.clay","wallMBX"], [64,112,"wall.clay","wallBX"],
    [64,96,"wall.clay","wallX"], [64,92,"wall.clay","wallTX"], [48,112,"wall.clay","wallBX"], [48,96,"wall.clay","wallX"], [48,92,"wall.clay","wallTX"],
    [32,112,"wall.clay","wallBW"], [32,96,"wall.clay","wallW"], [32,92,"wall.clay","wallTW"], [224,80,"cap.sod","capSE"], [208,80,"cap.sod","capS"],
    [192,80,"cap.sod","capS"], [176,80,"cap.sod","capS"], [160,80,"cap.sod","capSW"], [96,80,"cap.sod","capSE"], [80,80,"cap.sod","capS"], [64,80,"cap.sod","capS"],
    [48,80,"cap.sod","capS"], [32,80,"cap.sod","capSW"], [96,112,"wall.clay","wallBE"], [80,112,"wall.clay","wallBW"], [80,104,"wall.clay","wallInset"],
    [96,104,"cap.clay","capHE"], [80,104,"cap.clay","capHW"], [96,136,"wall.clay","wallBE"], [80,136,"wall.clay","wallBW"], [96,128,"cap.clay","capHE"],
    [80,128,"cap.clay","capHW"], [96,160,"wall.clay","wallBE"], [80,160,"wall.clay","wallBW"], [96,152,"cap.clay","capHE"], [80,152,"cap.clay","capHW"],
  ],
  groups: [
    ["sod",4,[[3,4],[4,4],[3,5],[5,4],[4,5],[3,6],[6,4],[5,5],[4,6],[3,7],[7,4],[6,5],[5,6],[4,7],[3,8],[7,5],[6,6],[5,7],[4,8],[7,6],[6,7],[5,8],[7,7],[6,8],[7,8]]],
    ["sod",4,[[11,4],[12,4],[11,5],[13,4],[12,5],[11,6],[14,4],[13,5],[12,6],[11,7],[15,4],[14,5],[13,6],[12,7],[11,8],[15,5],[14,6],[13,7],[12,8],[15,6],[14,7],[13,8],[15,7],[14,8],[15,8]]],
    ["stone",4,[[18,4],[19,4],[18,5],[20,4],[19,5],[18,6],[20,5],[19,6],[20,6]]],
    ["clay",3,[[6,9],[7,9]]],
    ["clay",2,[[6,10],[7,10]]],
    ["clay",1,[[6,11],[7,11]]],
  ],
};
