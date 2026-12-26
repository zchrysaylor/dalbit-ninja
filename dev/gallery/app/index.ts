import {
  appInterval,
  array,
  boolean,
  defineApp,
  mutation,
  number,
  object,
  query,
  router,
  string,
  type MutationContext,
  type QueryContext,
} from "apps";
import {
  Catalog,
  Images,
  Labels,
  matches,
  PushedSheet,
  Sheet,
  sheetName,
  spriteId,
  spriteIds,
  TagCounts,
  Tagged,
  tagName,
  type SheetValue,
} from "./schema.js";

/** Tables are created by the files in migrations/. */
const requirements = {
  icons: [{ src: "data:image/svg+xml;base64,PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHZpZXdCb3g9IjAgMCAxNiAxNiIgc2hhcGUtcmVuZGVyaW5nPSJjcmlzcEVkZ2VzIj48cGF0aCBmaWxsPSIjMWIyMTU0IiBkPSJNMSAwaDE0djFoMXYxNGgtMXYxSDF2LTFIMFYxaDF6Ii8+PHBhdGggZmlsbD0iI2VlZGI5YSIgZD0iTTYgMmg0djFoMnYyaDF2M0gzVjVoMVYzaDJ6Ii8+PHBhdGggZmlsbD0iI2QwZGE5MSIgZD0iTTAgMCIvPjxwYXRoIGZpbGw9IiNlYmVkZTkiIGQ9Ik02IDNoM3YxSDZ6TTUgNGgydjFINXoiLz48cGF0aCBmaWxsPSIjMTAxNDFmIiBkPSJNMiA4aDEydjFoMXYxSDFWOWgxeiIvPjxwYXRoIGZpbGw9IiM1NzcyNzciIGQ9Ik0zIDhoMXYxSDN6TTYgOGgxdjFINnpNOSA4aDF2MUg5ek0xMiA4aDF2MWgtMXoiLz48cGF0aCBmaWxsPSIjOTI1MjIzIiBkPSJNMyAxMGgxMHY0SDN6Ii8+PHBhdGggZmlsbD0iI2VjZGFiYiIgZD0iTTQgMTFoMnYySDR6TTcgMTFoMnYzSDd6TTEwIDExaDJ2MmgtMnoiLz48cGF0aCBmaWxsPSIjYThiNWIyIiBkPSJNMiAxNGgxMnYxSDJ6Ii8+PC9zdmc+Cg==", mimeType: "image/svg+xml" }],
};

type Ctx = QueryContext<typeof requirements>;
type WriteCtx = MutationContext<typeof requirements>;

type SheetRow = {
  path: string;
  origin: string;
  width: number;
  height: number;
  hash: string;
  pieces: string;
  updated_at: number;
};

const ART_PATH = /^art\/[a-z0-9/-]+\.png$/;
const MAX_PNG_BASE64 = 1_900_000;

/** The game's test suite writes this file, listing every art file the game opens. */
const LOADED_ART = "https://raw.githubusercontent.com/zchrysaylor/dalbit-ninja/main/art/loaded.txt";

const readSheets = (sql: Ctx["sql"]): SheetValue[] =>
  sql
    .exec<SheetRow>("SELECT path, origin, width, height, hash, pieces, updated_at FROM sheets ORDER BY path")
    .toArray()
    .map(({ updated_at, pieces, ...row }) => ({
      ...row,
      updatedAt: updated_at,
      pieces: Sheet.parse({ ...row, updatedAt: updated_at, pieces: JSON.parse(pieces) }).pieces,
    }));

/** Tags per sprite id. Ids of sprites that are gone stay stored, so art that comes back keeps its tags. */
const readTags = (sql: Ctx["sql"]): Map<string, string[]> => {
  const tags = new Map<string, string[]>();
  for (const row of sql.exec<{ sprite: string; tag: string }>("SELECT sprite, tag FROM sprite_tags ORDER BY sprite, tag")) {
    const known = tags.get(row.sprite);
    if (known === undefined) tags.set(row.sprite, [row.tag]);
    else known.push(row.tag);
  }
  return tags;
};

const readGame = (sql: Ctx["sql"]) => {
  const [row] = sql.exec<{ paths: string; checked_at: number }>("SELECT paths, checked_at FROM game_art").toArray();
  return row === undefined ? undefined : { paths: JSON.parse(row.paths) as string[], checkedAt: row.checked_at };
};

const countTags = (sql: Ctx["sql"]) => {
  const tagsOf = readTags(sql);
  const counts = new Map<string, number>();
  let untagged = 0;
  for (const id of readSheets(sql).flatMap(spriteIds)) {
    const tags = tagsOf.get(id) ?? [];
    if (tags.length === 0) untagged += 1;
    for (const tag of tags) counts.set(tag, (counts.get(tag) ?? 0) + 1);
  }
  return {
    tags: [...counts].map(([tag, count]) => ({ tag, count })).sort((a, b) => a.tag.localeCompare(b.tag)),
    untagged,
  };
};

export const catalog = query(
  {
    description: "List every sheet with its named pieces, without image data. Large; agents should use search.",
    input: object({}),
    output: Catalog,
  },
  async ({ sql }: Ctx) => readSheets(sql),
);

export const images = query(
  {
    description: "Read raw base64 PNGs for the gallery page. Agents should use view, which returns a visible image.",
    input: object({ paths: array(string()) }),
    output: Images,
  },
  async ({ sql }: Ctx, { paths }) =>
    sql
      .exec<{ path: string; hash: string; png: string }>(
        "SELECT path, hash, png FROM sheets WHERE path IN (SELECT value FROM json_each(?))",
        JSON.stringify(paths),
      )
      .toArray()
      .map((row) => ({ ...row })),
);

export const search = query(
  {
    description:
      "Find sprites by words in their id, path or tags, such as 'joseon lantern'. Returns ids, file paths, pixel rectangles, tags and whether the game loads the file.",
    input: object({
      text: string({ description: "Every word must match. Empty lists everything." }).default(""),
      origin: string({ description: "joseon, ninja or custom" }).optional(),
      tags: array(string()).optional(),
      untagged: boolean({ description: "Only sprites that still need tags" }).optional(),
      inGame: boolean({ description: "Whether the game on GitHub's main branch loads the file" }).optional(),
      limit: number().default(50),
    }),
  },
  async ({ sql }: Ctx, { text, origin, tags = [], untagged, inGame, limit }) => {
    const tagsOf = readTags(sql);
    const game = readGame(sql);
    if (inGame !== undefined && game === undefined) {
      throw new Error("Not known yet: art/loaded.txt has not been found on the repo's main branch.");
    }
    const loaded = new Set(game?.paths);
    const wanted = tags.map(tagName);
    const found = readSheets(sql)
      .filter((sheet) => origin === undefined || sheet.origin === origin)
      .filter((sheet) => inGame === undefined || loaded.has(sheet.path) === inGame)
      .flatMap((sheet) =>
        (sheet.pieces.length > 0
          ? sheet.pieces
          : [{ name: undefined, x: 0, y: 0, w: sheet.width, h: sheet.height }]
        ).map(({ name, ...rect }) => ({
          id: spriteId(sheet.path, name),
          path: sheet.path,
          origin: sheet.origin,
          ...rect,
          tags: tagsOf.get(spriteId(sheet.path, name)) ?? [],
          ...(game === undefined ? {} : { inGame: loaded.has(sheet.path) }),
        })),
      )
      .filter((sprite) => wanted.every((tag) => sprite.tags.includes(tag)))
      .filter((sprite) => untagged !== true || sprite.tags.length === 0)
      .filter((sprite) => matches(text, sprite.path, sprite.id, sprite.tags));
    return { total: found.length, sprites: found.slice(0, Math.max(1, Math.min(500, Math.floor(limit)))) };
  },
);

export const view = query(
  {
    description:
      "See a sprite. Takes an id from search and returns its PNG as an image, plus the piece's rectangle when the file is a sheet.",
    input: object({ id: string({ description: "e.g. ninja-crate, joseon-weapons or joseon-weapons/hwando" }) }),
  },
  async ({ sql }: Ctx, { id }) => {
    const [name = "", pieceName] = id.split("/");
    const sheet = readSheets(sql).find((entry) => sheetName(entry.path) === name);
    if (sheet === undefined) throw new Error(`No sprite named "${name}". Call search first.`);
    const piece = sheet.pieces.find((entry) => entry.name === pieceName);
    if (pieceName !== undefined && piece === undefined) {
      throw new Error(`${name} has no piece "${pieceName}". Call search with text "${name}".`);
    }
    const { png } = sql.exec<{ png: string }>("SELECT png FROM sheets WHERE path = ?", sheet.path).one();
    return {
      path: sheet.path,
      origin: sheet.origin,
      size: { w: sheet.width, h: sheet.height },
      tags: readTags(sql).get(id) ?? [],
      ...(piece === undefined ? {} : { piece }),
      image: { type: "image", mimeType: "image/png", data: png },
    };
  },
);

export const push = mutation(
  {
    description:
      "Add or replace sheets by path. Agents working in the repo should run dev/gallery/push, which reads the slices and calls this.",
    input: object({ sheets: array(PushedSheet) }),
    output: object({ pushed: number() }),
  },
  async ({ sql }: WriteCtx, { sheets }) => {
    for (const { path, png, pieces, width, height } of sheets) {
      if (!ART_PATH.test(path)) throw new Error(`"${path}" is not a lowercase art/*.png path.`);
      if (!png.startsWith("iVBORw0KGgo")) throw new Error(`${path} is not a base64 PNG.`);
      if (png.length > MAX_PNG_BASE64) throw new Error(`${path} is too large for one row (2 MB).`);
      const outside = pieces.find((p) => p.x < 0 || p.y < 0 || p.x + p.w > width || p.y + p.h > height);
      if (outside !== undefined) throw new Error(`${path}: slice "${outside.name}" lies outside the sheet.`);
    }
    sql.transaction(() => {
      for (const sheet of sheets) {
        // A renamed or moved file arrives as a new path with the same image: carry its tags over.
        const [same] = sql
          .exec<{ path: string }>(
            "SELECT path FROM sheets WHERE png = ? AND NOT EXISTS (SELECT 1 FROM sheets WHERE path = ?) LIMIT 1",
            sheet.png,
            sheet.path,
          )
          .toArray();
        if (same !== undefined) {
          for (const piece of [undefined, ...sheet.pieces.map(({ name }) => name)]) {
            sql.exec(
              "INSERT OR IGNORE INTO sprite_tags (sprite, tag) SELECT ?, tag FROM sprite_tags WHERE sprite = ?",
              spriteId(sheet.path, piece),
              spriteId(same.path, piece),
            );
          }
        }
        sql.exec(
          `INSERT INTO sheets (path, origin, width, height, hash, pieces, png, updated_at)
           VALUES (?, ?, ?, ?, ?, ?, ?, ?)
           ON CONFLICT (path) DO UPDATE SET origin = excluded.origin, width = excluded.width,
             height = excluded.height, hash = excluded.hash, pieces = excluded.pieces,
             png = excluded.png, updated_at = excluded.updated_at`,
          sheet.path,
          sheet.origin,
          sheet.width,
          sheet.height,
          sheet.hash,
          JSON.stringify(sheet.pieces),
          sheet.png,
          sheet.updatedAt,
        );
      }
    });
    return { pushed: sheets.length };
  },
);

export const remove = mutation(
  {
    description: "Remove sheets from the gallery by path, after their files were deleted or renamed in the repo.",
    input: object({ paths: array(string()) }),
    output: object({ removed: number() }),
  },
  async ({ sql }: WriteCtx, { paths }) => {
    const removed = sql
      .exec<{ path: string }>(
        "DELETE FROM sheets WHERE path IN (SELECT value FROM json_each(?)) RETURNING path",
        JSON.stringify(paths),
      )
      .toArray().length;
    return { removed };
  },
);

export const labels = query(
  { description: "Every sprite's tags and the game's art files, for the gallery page. Agents should use tags and search.", input: object({}), output: Labels },
  async ({ sql }: Ctx) => {
    const game = readGame(sql);
    return {
      sprites: [...readTags(sql)].map(([id, tags]) => ({ id, tags })),
      ...(game === undefined ? {} : { game }),
    };
  },
);

export const tags = query(
  {
    description: "List every tag with how many sprites carry it. Call this before tag, so you reuse what exists.",
    input: object({}),
    output: TagCounts,
  },
  async ({ sql }: Ctx) => countTags(sql),
);

export const tag = mutation(
  {
    description:
      "Add or remove tags on sprites, many at once. Reuse tags from the tags tool: one that no sprite has yet is refused unless you also list it in newTags.",
    input: object({
      changes: array(
        object({
          id: string({ description: "Sprite id from search, e.g. joseon-weapons/hwando" }),
          add: array(string()).optional(),
          remove: array(string()).optional(),
        }),
      ),
      newTags: array(string()).optional(),
    }),
    output: Tagged,
  },
  async ({ sql }: WriteCtx, { changes, newTags = [] }) => {
    const ids = new Set(readSheets(sql).flatMap(spriteIds));
    const existing = countTags(sql).tags.map((entry) => entry.tag);
    const allowed = new Set([...existing, ...newTags.map(tagName)]);
    const rows = { add: [] as [string, string][], remove: [] as [string, string][] };
    for (const { id, add = [], remove = [] } of changes) {
      if (!ids.has(id)) throw new Error(`No sprite "${id}". Call search for ids; tag the pieces of a sliced sheet, not the sheet.`);
      for (const text of add) {
        const name = tagName(text);
        if (name === "" || name === "untagged") throw new Error(`"${text}" cannot be a tag.`);
        if (!allowed.has(name)) {
          throw new Error(`"${name}" is not a tag yet. Reuse one of: ${existing.join(", ")}. If none fits, list it in newTags.`);
        }
        rows.add.push([id, name]);
      }
      for (const text of remove) rows.remove.push([id, tagName(text)]);
    }
    sql.transaction(() => {
      sql.exec(
        `DELETE FROM sprite_tags WHERE (sprite, tag) IN
           (SELECT json_extract(value, '$[0]'), json_extract(value, '$[1]') FROM json_each(?))`,
        JSON.stringify(rows.remove),
      );
      sql.exec(
        `INSERT OR IGNORE INTO sprite_tags (sprite, tag)
           SELECT json_extract(value, '$[0]'), json_extract(value, '$[1]') FROM json_each(?)`,
        JSON.stringify(rows.add),
      );
    });
    return { changed: changes.length };
  },
);

export const renameTag = mutation(
  {
    description: "Rename a tag everywhere. Renaming to a tag that exists merges the two.",
    input: object({ from: string(), to: string() }),
    output: Tagged,
  },
  async ({ sql }: WriteCtx, input) => {
    const [from, to] = [tagName(input.from), tagName(input.to)];
    if (to === "" || to === "untagged") throw new Error(`"${input.to}" cannot be a tag.`);
    if (from === to) return { changed: 0 };
    return sql.transaction(() => {
      sql.exec("INSERT OR IGNORE INTO sprite_tags (sprite, tag) SELECT sprite, ? FROM sprite_tags WHERE tag = ?", to, from);
      const gone = sql.exec<{ sprite: string }>("DELETE FROM sprite_tags WHERE tag = ? RETURNING sprite", from).toArray();
      return { changed: gone.length };
    });
  },
);

export const syncGame = mutation(
  {
    description:
      "Read art/loaded.txt from the repo's main branch on GitHub, which lists the art the game loads. Runs on a schedule; call it to refresh now.",
    input: object({}),
    output: object({ status: number({ description: "GitHub's HTTP status" }), files: number() }),
  },
  async ({ sql, fetch, signal }: MutationContext<typeof requirements, "app">) => {
    const response = await fetch(LOADED_ART, { signal });
    // The file may not be on main yet. Keep the last list that worked.
    if (!response.ok) return { status: response.status, files: readGame(sql)?.paths.length ?? 0 };
    const paths = (await response.text()).split("\n").filter((line) => ART_PATH.test(line));
    sql.exec(
      `INSERT INTO game_art (id, paths, checked_at) VALUES (1, ?, ?)
       ON CONFLICT (id) DO UPDATE SET paths = excluded.paths, checked_at = excluded.checked_at`,
      JSON.stringify(paths),
      Date.now(),
    );
    return { status: response.status, files: paths.length };
  },
);

export default defineApp(requirements, {
  schedules: { game: appInterval({ minutes: 30 }, syncGame, {}) },
  tools: router(
    { search, view, tags, tag, renameTag, syncGame, catalog, images, labels, push, remove },
    {
      title: "Dalbit Gallery",
      description: "Every sprite, tile and UI sheet in the Dalbit Ninja game, sliced into named pieces.",
      instructions: [
        "The gallery mirrors the PNGs under art/ in the dalbit-ninja repo. The repo is the source of truth.",
        "Call search to find a sprite, then view with its id to look at it.",
        "origin is joseon (custom Joseon-era art), ninja (Ninja Adventure pack) or custom (everything else).",
        "Tags are stored only here, never in the repo. Call tags before tag and reuse what exists; create a tag only when none fits.",
        "inGame is per file and comes from art/loaded.txt on the repo's main branch, so it changes when a branch is merged.",
        "To add or update art, run dev/gallery/push in the repo instead of calling push by hand.",
        "The page accepts ?q=<words>, ?origin=<origin>, ?tags=<tag>,<tag>, ?game=yes|no and ?sprite=<id>, so you can link the user to exact sprites.",
      ].join("\n"),
    },
  ),
});
