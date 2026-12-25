import { TERRAIN_QUADS } from "./data/atlas";
import { loadTilePainter, outlineCell } from "./tiles";
import type { LabInitializer } from "./types";

const COLUMNS = 4;
const ROWS = 3;
const VERTEX_COLUMNS = COLUMNS + 1;
const VERTEX_ROWS = ROWS + 1;

const PRESETS = {
  clear: [],
  diag: [6, 12],
  path: [1, 2, 6, 7, 11, 12, 16, 17],
} as const;

/** Chapter 06 lab: paint grid vertices and watch the four cells around each one change. */
export const initLab: LabInitializer = async (root, kit) => {
  const painter = await loadTilePainter();
  const painted = new Set<number>([6, 7, 11]);
  const vertices = Array.from({ length: VERTEX_COLUMNS * VERTEX_ROWS }, (_, index) => {
    const x = index % VERTEX_COLUMNS;
    const y = Math.floor(index / VERTEX_COLUMNS);
    return `<button type="button" aria-label="Vertex ${x + 1}, ${y + 1}" style="left:${(x * 100) / COLUMNS}%;top:${(y * 100) / ROWS}%"></button>`;
  }).join("");

  const lab = kit.mount(root, {
    title: "06 / Dirt brush",
    subtitle: "Ground · floor layer",
    visual: `<div class="paint">${kit.canvas(COLUMNS * 16, ROWS * 16, "Paint on four by three grass cells")}${vertices}</div>`,
    controls: kit.action("clear", "Clear") + kit.action("diag", "Opposite corners") + kit.action("path", "Path"),
    hint: "Clear the patch, toggle one interior vertex to see all four adjacent cells react, or apply Opposite corners for diagonal mask 5.",
    update(_mode, ctx) {
      const c = ctx.canvas();
      painter.grass(c, COLUMNS * 16, ROWS * 16);
      c.strokeStyle = "#12223560";
      let selectedMask = 0;
      let dirtCells = 0;
      for (let y = 0; y < ROWS; y++) {
        for (let x = 0; x < COLUMNS; x++) {
          const nw = y * VERTEX_COLUMNS + x;
          const sw = nw + VERTEX_COLUMNS;
          // Bit order: 1 SE, 2 SW, 4 NW, 8 NE.
          const mask = [sw + 1, sw, nw, nw + 1].reduce(
            (sum, vertex, bit) => sum + (painted.has(vertex) ? 1 << bit : 0),
            0,
          );
          const quad = TERRAIN_QUADS[mask - 1];
          if (quad) {
            painter.tile(c, x * 16, y * 16, "terrain.dirt", quad);
            dirtCells++;
          }
          if (x === 1 && y === 1) selectedMask = mask;
          c.strokeRect(x * 16 + 0.5, y * 16 + 0.5, 15, 15);
        }
      }
      outlineCell(c, "#ffedaf", 16, 16);
      root.querySelectorAll(".paint button").forEach((button, index) => {
        button.setAttribute("aria-pressed", String(painted.has(index)));
      });
      const quad = TERRAIN_QUADS[selectedMask - 1];
      ctx.panel(
        quad ? { html: `<code>${quad}</code>` } : "Bare grass",
        [
          ["NW · NE · SW · SE", [4, 8, 2, 1].map((bit) => bit & selectedMask).join(" + ")],
          ["Cell (2, 2) mask", selectedMask],
          ["Vertices painted", painted.size],
          ["Cells with dirt", dirtCells],
        ],
        "Gold dots are painted. Only the four touching the outline can change this cell’s tile.",
      );
    },
  });

  root.querySelectorAll<HTMLButtonElement>(".paint button").forEach((button, index) => {
    button.addEventListener("click", () => {
      if (!painted.delete(index)) painted.add(index);
      lab.redraw();
    });
  });
  for (const [id, preset] of Object.entries(PRESETS)) {
    lab.onClick(id, () => {
      painted.clear();
      for (const vertex of preset) painted.add(vertex);
      lab.redraw();
    });
  }
};
