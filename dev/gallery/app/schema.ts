/** Shared data shapes; safe to import from browser and server code. */
import { array, number, object, string, type Infer } from "apps";

export const Piece = object({
  name: string({ description: "Aseprite slice name" }),
  x: number(),
  y: number(),
  w: number(),
  h: number(),
});

const sheetFields = {
  path: string({ description: "Repo path of the PNG, e.g. art/sprites/joseon/joseon-weapons.png" }),
  origin: string({ description: "joseon | ninja | custom" }),
  width: number(),
  height: number(),
  hash: string({ description: "Content hash of the PNG, its slices and origin" }),
  updatedAt: number({ description: "Unix ms when the art last changed" }),
  pieces: array(Piece),
};

export const Sheet = object(sheetFields);
export const PushedSheet = object({ ...sheetFields, png: string({ description: "Base64 PNG" }) });

export const Catalog = array(Sheet);
export const Images = array(object({ path: string(), hash: string(), png: string() }));

export const TagCounts = object({
  tags: array(object({ tag: string(), count: number() })),
  untagged: number({ description: "Sprites without any tag" }),
});

/** What the page needs besides the sheets: each sprite's tags, and the art the game loads. */
export const Labels = object({
  sprites: array(object({ id: string(), tags: array(string()) })),
  /** Missing until art/loaded.txt has been read from GitHub once. */
  game: object({ paths: array(string()), checkedAt: number() }).optional(),
});

export const Tagged = object({ changed: number({ description: "Sprites whose tags were sent" }) });

export type PieceValue = Infer<typeof Piece>;
export type SheetValue = Infer<typeof Sheet>;
export type LabelsValue = Infer<typeof Labels>;

/**
 * Name used in sprite ids: the file name without `.png`, as in `joseon-weapons`. UI themes repeat
 * file names, so `art/ui/paper/button.png` is `ui-paper-button`, its key in the game's `GArt`.
 */
export const sheetName = (path: string): string => {
  const parts = path.slice(0, -4).split("/");
  return parts[1] === "ui" ? parts.slice(1).join("-") : (parts.at(-1) ?? path);
};

/** `joseon-weapons/hwando` for a slice, `ninja-crate` for a file that is one sprite. */
export const spriteId = (path: string, piece?: string): string =>
  piece === undefined ? sheetName(path) : `${sheetName(path)}/${piece}`;

/** The ids a sheet shows: one per slice, or one for the whole file. */
export const spriteIds = (sheet: Pick<SheetValue, "path" | "pieces">): string[] =>
  sheet.pieces.length === 0 ? [spriteId(sheet.path)] : sheet.pieces.map((piece) => spriteId(sheet.path, piece.name));

/** Tags are lowercase words joined by hyphens. */
export const tagName = (text: string): string =>
  text.toLowerCase().trim().replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "");

/** Every word must appear somewhere in the sprite's path, slice name or tags. */
export const matches = (text: string, path: string, piece = "", tags: readonly string[] = []): boolean => {
  const haystack = `${path}/${piece} ${tags.join(" ")}`.toLowerCase();
  return text.toLowerCase().split(/\s+/).every((word) => haystack.includes(word));
};
