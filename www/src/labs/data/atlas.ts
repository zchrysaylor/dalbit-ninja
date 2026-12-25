import type { Atlas } from "./types";

/** Pixel rectangle of every named quad in the tilesets the labs draw, from `TileAtlas`. */
export const ATLAS: Atlas = {
  "cap.clay": {
    capE: [48,96,16,16], capHE: [240,80,16,16], capHW: [208,80,16,16], capHX: [224,80,16,16], capN: [32,80,16,16], capNE: [48,80,16,16], capNW: [16,80,16,16],
    capS: [224,96,16,16], capSE: [240,96,16,16], capSW: [208,96,16,16], capSolo: [192,80,16,16], capVN: [0,80,16,16], capVS: [192,96,16,16], capVX: [0,96,16,16],
    capW: [16,96,16,16], capX: [32,96,16,16], capXcNE: [16,128,16,16], capXcNW: [0,128,16,16], capXcSE: [16,144,16,16], capXcSW: [0,144,16,16], turnNE: [24,128,8,8],
    turnNW: [0,128,8,8], turnSE: [24,152,8,8], turnSW: [0,152,8,8],
  },
  "cap.sod": {
    capE: [32,64,16,16], capHE: [80,80,16,16], capHW: [48,80,16,16], capHX: [64,80,16,16], capN: [16,48,16,16], capNE: [32,48,16,16], capNW: [0,48,16,16],
    capS: [16,80,16,16], capSE: [32,80,16,16], capSW: [0,80,16,16], capSolo: [80,48,16,16], capVN: [96,48,16,16], capVS: [96,80,16,16], capVX: [96,64,16,16],
    capW: [0,64,16,16], capX: [16,64,16,16], capXcNE: [64,48,16,16], capXcNW: [48,48,16,16], capXcSE: [64,64,16,16], capXcSW: [48,64,16,16], turnNE: [72,48,8,8],
    turnNW: [48,48,8,8], turnSE: [72,72,8,8], turnSW: [48,72,8,8],
  },
  "cap.sodDark": {
    capE: [32,112,16,16], capHE: [80,128,16,16], capHW: [48,128,16,16], capHX: [64,128,16,16], capN: [16,96,16,16], capNE: [32,96,16,16], capNW: [0,96,16,16],
    capS: [16,128,16,16], capSE: [32,128,16,16], capSW: [0,128,16,16], capSolo: [80,96,16,16], capVN: [96,96,16,16], capVS: [96,128,16,16], capVX: [96,112,16,16],
    capW: [0,112,16,16], capX: [16,112,16,16], capXcNE: [64,96,16,16], capXcNW: [48,96,16,16], capXcSE: [64,112,16,16], capXcSW: [48,112,16,16], turnNE: [72,96,8,8],
    turnNW: [48,96,8,8], turnSE: [72,120,8,8], turnSW: [48,120,8,8],
  },
  "cap.stone": {
    capE: [48,16,16,16], capHE: [240,0,16,16], capHW: [208,0,16,16], capHX: [224,0,16,16], capN: [32,0,16,16], capNE: [48,0,16,16], capNW: [16,0,16,16],
    capS: [224,16,16,16], capSE: [240,16,16,16], capSW: [208,16,16,16], capSolo: [192,0,16,16], capVN: [0,0,16,16], capVS: [192,16,16,16], capVX: [0,16,16,16],
    capW: [16,16,16,16], capX: [32,16,16,16], capXcNE: [16,48,16,16], capXcNW: [0,48,16,16], capXcSE: [16,64,16,16], capXcSW: [0,64,16,16], turnNE: [24,48,8,8],
    turnNW: [0,48,8,8], turnSE: [24,72,8,8], turnSW: [0,72,8,8],
  },
  "sticker.detail": {
    bone: [224,0,16,16], chips: [16,0,16,16], clover: [112,32,16,16], daisy: [32,0,16,16], dirtPatch: [144,0,16,16], flowers: [80,32,16,16],
    grassPatch: [48,32,16,16], leaves: [64,32,16,16], pebbles: [0,16,16,16], specks: [48,0,16,16], sprout: [96,32,16,16], sticks: [112,0,16,16], stones: [64,0,16,16],
    tuft1: [0,32,16,16], tuft2: [16,32,16,16], tuft3: [32,32,16,16], twigs: [0,0,16,16],
  },
  "terrain.dirt": {
    groundCoNE: [80,32,16,16], groundCoNW: [96,32,16,16], groundCoSE: [80,16,16,16], groundCoSW: [96,16,16,16], groundDiNE: [144,16,16,16], groundDiNW: [144,0,16,16],
    groundE: [0,16,16,16], groundN: [16,32,16,16], groundNE: [0,32,16,16], groundNW: [32,32,16,16], groundS: [16,0,16,16], groundSE: [0,0,16,16],
    groundSW: [32,0,16,16], groundW: [32,16,16,16], groundX: [16,16,16,16],
  },
  "wall.clay": {
    wallBE: [96,112,16,16], wallBW: [64,112,16,16], wallBX: [80,112,16,16], wallE: [96,96,16,16], wallInset: [80,96,8,8], wallMBE: [96,116,16,12],
    wallMBV: [256,116,16,12], wallMBW: [64,116,16,12], wallMBX: [80,116,16,12], wallME: [96,100,16,12], wallMV: [256,100,16,12], wallMW: [64,100,16,12],
    wallMX: [80,100,16,12], wallTE: [96,108,16,4], wallTV: [256,108,16,4], wallTW: [64,108,16,4], wallTX: [80,108,16,4], wallV: [256,96,16,16],
    wallVB: [256,112,16,16], wallW: [64,96,16,16], wallX: [80,96,16,16],
  },
  "wall.stone": {
    wallBE: [96,32,16,16], wallBW: [64,32,16,16], wallBX: [80,32,16,16], wallE: [96,16,16,16], wallInset: [80,16,8,8], wallMBE: [96,36,16,12],
    wallMBV: [256,36,16,12], wallMBW: [64,36,16,12], wallMBX: [80,36,16,12], wallME: [96,20,16,12], wallMV: [256,20,16,12], wallMW: [64,20,16,12],
    wallMX: [80,20,16,12], wallTE: [96,28,16,4], wallTV: [256,28,16,4], wallTW: [64,28,16,4], wallTX: [80,28,16,4], wallV: [256,16,16,16], wallVB: [256,32,16,16],
    wallW: [64,16,16,16], wallX: [80,16,16,16],
  },
};

/** Cap quad for each 4-bit cardinal neighbor mask (`tileRules.CAP_MASK_NAMES`). */
export const CAP_MASK_NAMES: readonly string[] = ["capSolo","capVS","capHW","capSW","capVN","capVX","capNW","capW","capHE","capSE","capHX","capS","capNE","capE","capN","capX"];

/** Dirt quad for terrain masks 1 to 15, so mask `m` is at index `m - 1`. */
export const TERRAIN_QUADS: readonly string[] = ["groundSE","groundSW","groundS","groundNW","groundDiNW","groundW","groundCoNE","groundNE","groundE","groundDiNE","groundCoNW","groundN","groundCoSW","groundCoSE","groundX"];
