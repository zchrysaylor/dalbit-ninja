/** Turns sheets and labels into the sprites and sections the page shows. */
import { matches, sheetName, spriteId, type LabelsValue, type SheetValue } from "../schema.js";

export type Sprite = {
  id: string;
  label: string;
  sheet: SheetValue;
  tags: readonly string[];
  /** Whether the game loads this file; undefined until that is known. */
  inGame: boolean | undefined;
  x: number;
  y: number;
  w: number;
  h: number;
};

export type Filter = { origin: string; game: string; tags: readonly string[]; text: string };

export type Section = { key: string; title: string; folder: string; updatedAt: number; sheet?: SheetValue; sprites: Sprite[] };

/** Stands in the tag filter for "has no tags"; the server refuses it as a real tag. */
export const UNTAGGED = "untagged";

export const accepts = (sprite: Sprite, { origin, game, tags, text }: Filter): boolean =>
  (origin === "all" || sprite.sheet.origin === origin) &&
  (game === "all" || sprite.inGame === (game === "yes")) &&
  tags.every((tag) => (tag === UNTAGGED ? sprite.tags.length === 0 : sprite.tags.includes(tag))) &&
  matches(text, sprite.sheet.path, sprite.id, sprite.tags);

/** Every sprite: one per slice, or one for a file without slices. */
export function buildSprites(sheets: readonly SheetValue[], labels: LabelsValue | undefined): Sprite[] {
  const tags = new Map(labels?.sprites.map((entry) => [entry.id, entry.tags]));
  const loaded = labels?.game === undefined ? undefined : new Set(labels.game.paths);
  return sheets.flatMap((sheet) => {
    const pieces =
      sheet.pieces.length > 0 ? sheet.pieces : [{ name: undefined, x: 0, y: 0, w: sheet.width, h: sheet.height }];
    return pieces.map(({ name, ...rect }) => {
      const id = spriteId(sheet.path, name);
      return {
        id,
        label: name ?? fileName(sheet.path),
        sheet,
        tags: tags.get(id) ?? [],
        inGame: loaded?.has(sheet.path),
        ...rect,
      };
    });
  });
}

/** The whole image of a sliced sheet. It has no tags of its own; its pieces do. */
export const wholeSheet = (sheet: SheetValue, inGame: boolean | undefined): Sprite => ({
  id: spriteId(sheet.path),
  label: sheetName(sheet.path),
  sheet,
  tags: [],
  inGame,
  x: 0,
  y: 0,
  w: sheet.width,
  h: sheet.height,
});

export const findSprite = (sprites: readonly Sprite[], id: string): Sprite | undefined => {
  const found = sprites.find((sprite) => sprite.id === id);
  if (found !== undefined) return found;
  const piece = sprites.find((sprite) => sheetName(sprite.sheet.path) === id);
  return piece === undefined ? undefined : wholeSheet(piece.sheet, piece.inGame);
};

const folderOf = (path: string) => path.slice(0, path.lastIndexOf("/"));
const fileName = (path: string) => path.slice(path.lastIndexOf("/") + 1, -4);

/** A sliced sheet is its own section. Files that are one sprite share a section with their folder and origin. */
export function buildSections(sprites: readonly Sprite[], newestFirst: boolean): Section[] {
  const sections = new Map<string, Section>();
  for (const sprite of sprites) {
    const { sheet } = sprite;
    const sliced = sheet.pieces.length > 0;
    const folder = folderOf(sheet.path);
    const key = sliced ? sheet.path : `${folder}:${sheet.origin}`;
    const section = sections.get(key);
    if (section === undefined) {
      sections.set(key, {
        key,
        title: sliced ? sheetName(sheet.path) : `${sheet.origin} ${folder.slice(4).replaceAll("/", " ")}`,
        folder,
        updatedAt: sheet.updatedAt,
        ...(sliced ? { sheet } : {}),
        sprites: [sprite],
      });
    } else {
      section.sprites.push(sprite);
      section.updatedAt = Math.max(section.updatedAt, sheet.updatedAt);
    }
  }
  const list = [...sections.values()];
  if (newestFirst) {
    list.sort((a, b) => b.updatedAt - a.updatedAt || a.key.localeCompare(b.key));
    for (const section of list) {
      if (section.sheet === undefined) section.sprites.sort((a, b) => b.sheet.updatedAt - a.sheet.updatedAt);
    }
  }
  return list;
}
