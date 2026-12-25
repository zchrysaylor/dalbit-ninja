import type { RouteTrace } from "./types";

/** Lua A* output: four routes with the horizontal bridge, then the same four without it. */
export const ROUTES: readonly RouteTrace[] = [
  { nodes: 396, start: [88,88,32], goal: [184,88,32], cost: 96, path: [[184,88,32]] },
  { nodes: 396, start: [88,200,0], goal: [184,88,32], cost: 198.85483399594, path: [[88,184,0],[88,168,8],[88,152,16],[88,136,24],[88,120,32],[136,104,32],[184,88,32]] },
  { nodes: 396, start: [136,40,0], goal: [136,184,0], cost: 144, path: [[136,184,0]] },
  { nodes: 396, start: [88,88,32], goal: [296,88,32], cost: -1, path: [] },
  { nodes: 390, start: [88,88,32], goal: [184,88,32], cost: -1, path: [] },
  { nodes: 390, start: [88,200,0], goal: [184,88,32], cost: -1, path: [] },
  { nodes: 390, start: [136,40,0], goal: [136,184,0], cost: 144, path: [[136,184,0]] },
  { nodes: 390, start: [88,88,32], goal: [296,88,32], cost: -1, path: [] },
];
