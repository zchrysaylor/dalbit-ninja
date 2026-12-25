import type { LabInitializer, MetricRow } from "./types";

interface RefreshPath {
  readonly tab: string;
  readonly title: string;
  readonly rows: readonly MetricRow[];
  readonly copy: string;
}

const PATHS = {
  block: {
    tab: "Block",
    title: "Recompile the room",
    rows: [
      ["Geometry", "rebuild"],
      ["Static batches", "all"],
      ["Nav graph", "rebind"],
      ["Mask", "rebuild"],
      ["Footing", "resample"],
    ],
    copy: "The new floor can change collisions, visible faces and which surface supports a character.",
  },
  sticker: {
    tab: "Sticker",
    title: "Refresh stickers",
    rows: [
      ["Geometry", "reuse"],
      ["Static batches", "overlay + sorted"],
      ["Nav graph", "reuse"],
      ["Mask", "reuse"],
      ["Footing", "keep"],
    ],
    copy: "Rebuild sticker records and the flat sticker batches. Elevated decals rejoin the sorted stream.",
  },
  husk: {
    tab: "Husk",
    title: "Recreate Husks",
    rows: [
      ["Geometry", "reuse"],
      ["Static batches", "reuse"],
      ["Nav graph", "rebind"],
      ["Mask", "rebuild"],
      ["Footing", "resample"],
    ],
    copy: "The edit may have added or removed a bridge or a prop with a walkable top, so platform records are always collected again.",
  },
  soul: {
    tab: "Soul",
    title: "Recreate Souls",
    rows: [
      ["Geometry", "reuse"],
      ["Static batches", "reuse"],
      ["Nav graph", "reuse"],
      ["Mask", "reuse"],
      ["Footing", "new Souls"],
    ],
    copy: "Spawn the new Soul list and sample its footing. Dynamic actors enter the next draw.",
  },
  terrain: {
    tab: "Terrain",
    title: "Refresh terrain",
    rows: [
      ["Geometry", "reuse"],
      ["Static batches", "overlay + sorted"],
      ["Nav graph", "reuse"],
      ["Mask", "reuse"],
      ["Footing", "keep"],
    ],
    copy: "Recompute paint receivers and terrain tiles. Static geometry stays intact.",
  },
} satisfies Record<string, RefreshPath>;

const ORDER: readonly RefreshPath[] = [PATHS.block, PATHS.sticker, PATHS.husk, PATHS.soul, PATHS.terrain];

/** Chapter 13 lab: which derived structures each editor tool rebuilds. */
export const initLab: LabInitializer = (root, kit) => {
  kit.mount(root, {
    title: "13 / Refresh paths",
    subtitle: "Realm.refreshEdit",
    tabs: ORDER.map(({ tab }) => tab),
    visual: kit.shot("ghost-spawn", "In-game editor showing a spawn ghost"),
    hint: "Select each tool to trace its invalidation scope. Block rebuilds everything, Husk rebuilds what depends on platforms, and the paint tools leave the world alone.",
    update(mode, ctx) {
      const path = ORDER[mode];
      if (path) ctx.panel(path.title, path.rows, path.copy);
    },
  });
};
