/** One client per page, the live catalog and labels, and sheet images loaded once per content hash. */
import { createAppClient, mutationReference, queryReference } from "apps/client";
import { useSyncExternalStore } from "react";
import type { catalog as catalogOp, images as imagesOp, labels as labelsOp, tag as tagOp } from "../index.js";
import { Catalog, Images, Labels, Tagged, type SheetValue } from "../schema.js";

const client = createAppClient();
export const catalogAtom = client.queryAtom(queryReference<typeof catalogOp>("catalog"), {}, Catalog);
export const labelsAtom = client.queryAtom(queryReference<typeof labelsOp>("labels"), {}, Labels);
const imagesRef = queryReference<typeof imagesOp>("images");
const tagRef = mutationReference<typeof tagOp>("tag");

/** Someone typing a tag on the page means it, so new ones are allowed. The labels query then updates. */
export const saveTags = (id: string, change: { add?: string[]; remove?: string[] }) =>
  client.mutate(tagRef, { changes: [{ id, ...change }], newTags: change.add ?? [] }, Tagged);

const PATHS_PER_REQUEST = 24;
const urls = new Map<string, string>();
const requested = new Set<string>();
const listeners = new Set<() => void>();
let version = 0;

const notify = () => {
  version += 1;
  listeners.forEach((listener) => listener());
};

/** Fetch every sheet image not already loaded, first sheets first. */
export async function loadImages(sheets: readonly SheetValue[]): Promise<void> {
  const missing = sheets.filter((sheet) => !requested.has(sheet.hash));
  missing.forEach((sheet) => requested.add(sheet.hash));
  for (let at = 0; at < missing.length; at += PATHS_PER_REQUEST) {
    const batch = missing.slice(at, at + PATHS_PER_REQUEST);
    try {
      const rows = await client.query(imagesRef, { paths: batch.map((sheet) => sheet.path) }, Images);
      for (const row of rows) urls.set(row.hash, `data:image/png;base64,${row.png}`);
    } catch {
      // Let the next catalog update ask again.
      batch.forEach((sheet) => requested.delete(sheet.hash));
    }
    notify();
  }
}

/** Data URL for a sheet, or undefined while it loads. */
export const useImages = (): ((sheet: SheetValue) => string | undefined) => {
  useSyncExternalStore(
    (listener) => {
      listeners.add(listener);
      return () => listeners.delete(listener);
    },
    () => version,
  );
  return (sheet) => urls.get(sheet.hash);
};
