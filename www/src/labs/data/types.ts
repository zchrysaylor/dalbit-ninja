/** A named quad's pixel rectangle on its sheet. */
export type Quad = readonly [x: number, y: number, width: number, height: number];

/** Atlas quads by tileset, then quad name. */
export type Atlas = Readonly<Record<string, Readonly<Record<string, Quad>>>>;

/** One tile placed in projected room pixels. `clusterId` is present where a lab needs to pick out a block. */
export type TileRecord = readonly [x: number, y: number, tileset: string, quad: string, clusterId?: number];

/** A connected block from `mapGeometry.compile`. Heights are in steps and cells are one-based. */
export type BlockCluster = readonly [
  type: string,
  base: number,
  apex: number,
  cells: readonly (readonly [column: number, row: number])[],
  capGroup: number,
  supportedBy: string,
  maxSortY: number,
];

/** A packed collider footprint in ground-plane pixels. */
export interface ColliderRect {
  readonly clusterId: number;
  readonly x: number;
  readonly y: number;
  readonly width: number;
  readonly height: number;
}

/** An entry in the merged draw stream. `drawIndex` is one-based. */
export type SortEntry = readonly [drawIndex: number, kind: string, key: number, depth: number, reason: string];

type Waypoint = readonly [x: number, y: number, z: number];

/** One `NavGraph` path request. A negative cost means no route. */
export interface RouteTrace {
  readonly nodes: number;
  readonly start: Waypoint;
  readonly goal: Waypoint;
  readonly cost: number;
  readonly path: readonly Waypoint[];
}
