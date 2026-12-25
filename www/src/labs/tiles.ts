import { ATLAS } from "./data/atlas";
import type { Quad, TileRecord } from "./data/types";

const TILE = 16;

/** Sheets in `public/images/` that the canvas labs draw from. */
type Sheet =
  | "field"
  | "relief"
  | "bridge-wood-h"
  | "bridge-wood-v"
  | "dirt"
  | "floor-detail"
  | "player"
  | "shadow-medium";

type Context = CanvasRenderingContext2D;

/** Draws room art onto a lab canvas in projected room pixels. */
export interface TilePainter {
  tile(c: Context, x: number, y: number, tileset: string, quad: string): void;
  /** Fill the canvas area with plain sod. */
  grass(c: Context, width: number, height: number): void;
  /** Draw compiled tiles in order, with an optional opacity per tile. */
  tiles(c: Context, records: readonly TileRecord[], alpha?: (record: TileRecord) => number): void;
  /** Draw the canyon's horizontal and vertical bridge decks. */
  decks(c: Context): void;
  /** Draw the player with its feet anchor at (x, y). */
  player(c: Context, x: number, y: number): void;
  shadow(c: Context, x: number, y: number): void;
}

/**
 * Look up a quad's pixel rectangle.
 *
 * @returns The rectangle, or `undefined` when the tileset has no such quad.
 */
export function findQuad(tileset: string, quad: string): Quad | undefined {
  return ATLAS[tileset]?.[quad];
}

async function loadImage(sheet: Sheet): Promise<HTMLImageElement> {
  const image = new Image();
  image.src = `/images/${sheet}.png`;
  await image.decode();
  return image;
}

/** Load the sprite sheets and return a painter for them. */
export async function loadTilePainter(): Promise<TilePainter> {
  const [field, relief, bridgeH, bridgeV, dirt, detail, playerSheet, shadowSheet] = await Promise.all([
    loadImage("field"),
    loadImage("relief"),
    loadImage("bridge-wood-h"),
    loadImage("bridge-wood-v"),
    loadImage("dirt"),
    loadImage("floor-detail"),
    loadImage("player"),
    loadImage("shadow-medium"),
  ]);
  const sheetFor = (tileset: string): HTMLImageElement => {
    if (tileset.startsWith("cap.sod")) return field;
    if (tileset === "sticker.detail") return detail;
    return tileset === "terrain.dirt" ? dirt : relief;
  };

  const tile: TilePainter["tile"] = (c, x, y, tileset, quad) => {
    const rect = findQuad(tileset, quad);
    if (!rect) throw new Error(`Unknown quad ${tileset}/${quad}`);
    const [sheetX, sheetY, width, height] = rect;
    c.drawImage(sheetFor(tileset), sheetX, sheetY, width, height, x, y, width, height);
  };

  return {
    tile,
    grass(c, width, height) {
      for (let x = 0; x < width; x += TILE) for (let y = 0; y < height; y += TILE) tile(c, x, y, "cap.sod", "capX");
    },
    tiles(c, records, alpha = () => 1) {
      for (const record of records) {
        const [x, y, tileset, quad] = record;
        c.globalAlpha = alpha(record);
        tile(c, x, y, tileset, quad);
      }
      c.globalAlpha = 1;
    },
    decks(c) {
      c.drawImage(bridgeH, 112, 48);
      c.drawImage(bridgeV, 176, 96);
    },
    player(c, x, y) {
      c.drawImage(playerSheet, x - 12, y - 19);
    },
    shadow(c, x, y) {
      c.save();
      c.globalAlpha = 0.4;
      c.drawImage(shadowSheet, x - shadowSheet.width / 2, y + 3 - shadowSheet.height / 2);
      c.restore();
    },
  };
}

/** Draw one-pixel cell borders over a width × height area. */
export function gridLines(c: Context, color: string, width: number, height: number): void {
  c.fillStyle = color;
  for (let x = 0; x < width; x += TILE) c.fillRect(x, 0, 1, height);
  for (let y = 0; y < height; y += TILE) c.fillRect(0, y, width, 1);
}

/** Fill one-based cells with a flat color. */
export function fillCells(c: Context, cells: readonly (readonly [number, number])[], color: string): void {
  c.fillStyle = color;
  for (const [column, row] of cells) c.fillRect((column - 1) * TILE, (row - 1) * TILE, TILE, TILE);
}

/** Outline the cell whose top left pixel is (x, y). */
export function outlineCell(c: Context, color: string, x: number, y: number): void {
  c.strokeStyle = color;
  c.strokeRect(x + 0.5, y + 0.5, 15, 15);
}
