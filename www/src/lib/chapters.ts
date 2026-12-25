/** Ordered part headings matching the four sections of the monograph. */
export const PART_HEADINGS = [
  "Read the room",
  "Build the world",
  "Run a frame",
  "Change the map",
] as const;

/** Valid 1-based chapter orders in the monograph. */
export type ChapterOrder = 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 | 12 | 13 | 14;

/** Static metadata for a monograph chapter used by routing, TOC, and cross-links. */
export interface ChapterMeta {
  /** 1-based chapter number (1..14). */
  readonly order: ChapterOrder;
  /** Zero-padded 2-digit chapter identifier (`"01"`..`"14"`). */
  readonly id: string;
  /** URL slug under `/chapters/<slug>`. */
  readonly slug: string;
  /** Short chapter title shown in navigation and page titles. */
  readonly title: string;
  /** Zero-based index into `PART_HEADINGS`. */
  readonly partIndex: 0 | 1 | 2 | 3;
}

/** Canonical ordered list of all 14 monograph chapters. */
export const CHAPTERS: readonly ChapterMeta[] = [
  { order: 1, id: "01", slug: "01-the-crossing", title: "The crossing", partIndex: 0 },
  { order: 2, id: "02", slug: "02-coordinates", title: "Coordinates", partIndex: 0 },
  { order: 3, id: "03", slug: "03-room-data", title: "Room data", partIndex: 0 },
  { order: 4, id: "04", slug: "04-compilation", title: "Compilation", partIndex: 1 },
  { order: 5, id: "05", slug: "05-caps-and-walls", title: "Caps & walls", partIndex: 1 },
  { order: 6, id: "06", slug: "06-terrain-paint", title: "Terrain paint", partIndex: 1 },
  { order: 7, id: "07", slug: "07-surface-queries", title: "Surface queries", partIndex: 2 },
  { order: 8, id: "08", slug: "08-height-and-physics", title: "Height & physics", partIndex: 2 },
  { order: 9, id: "09", slug: "09-y-sort", title: "Y-sort", partIndex: 2 },
  { order: 10, id: "10", slug: "10-shadows-and-batches", title: "Shadows & batches", partIndex: 2 },
  { order: 11, id: "11", slug: "11-navigation", title: "Navigation", partIndex: 2 },
  { order: 12, id: "12", slug: "12-downhill-flight", title: "Downhill flight", partIndex: 2 },
  { order: 13, id: "13", slug: "13-the-editor", title: "The editor", partIndex: 3 },
  { order: 14, id: "14", slug: "14-debugging-and-reference", title: "Debugging & reference", partIndex: 3 },
] as const;

/**
 * Format a 1-based chapter number as a zero-padded 2-digit string.
 *
 * @param n - Positive integer chapter number.
 * @returns Zero-padded two-digit representation (e.g. `"01"`).
 */
export function pad2(n: number): string {
  return String(n).padStart(2, "0");
}

const HAN_DIGITS = ["", "一", "二", "三", "四", "五", "六", "七", "八", "九"] as const;

/**
 * Format 1 to 19 as a Han numeral, used for chapter and part numbers in the page chrome.
 *
 * @param n - Integer from 1 to 19.
 * @returns Han numeral (e.g. `"十四"` for 14).
 */
export function hanNumeral(n: number): string {
  const digit = HAN_DIGITS[n % 10];
  if (digit === undefined || n < 1 || n > 19) throw new RangeError(`No Han numeral for ${n}`);
  return n < 10 ? digit : `十${digit}`;
}

/**
 * Look up a chapter's metadata by 1-based order.
 *
 * @param order - 1-based chapter number (1..14).
 * @returns Matching chapter metadata, or `undefined` when out of range.
 */
export function chapterByOrder(order: number): ChapterMeta | undefined {
  return CHAPTERS[order - 1];
}

/**
 * Resolve the canonical path for a chapter by its 1-based order.
 *
 * @param order - 1-based chapter number (1..14).
 * @returns `/chapters/<slug>` path.
 */
export function chapterHref(order: number): string {
  const chapter = chapterByOrder(order);
  if (!chapter) throw new RangeError(`Unknown chapter order: ${order}`);
  return `/chapters/${chapter.slug}`;
}
