import { PLATEAU } from "./data/plateau";
import { fillCells, gridLines, loadTilePainter } from "./tiles";
import type { LabInitializer } from "./types";

const COLUMNS = 24;
const ROWS = 16;
const FLAT_COLORS: Readonly<Record<string, string>> = { sod: "#718c67", clay: "#aa735a", stone: "#8794a2" };

/** Chapter 04 lab: pick a compiled block cluster and see its cells, collider and column runs. */
export const initLab: LabInitializer = async (root, kit) => {
  const painter = await loadTilePainter();
  const options = PLATEAU.groups
    .map(
      ([type, base, apex], index) =>
        `<option value="${index + 1}" ${index === 2 ? "selected" : ""}>#${index + 1} · ${type} [${base}, ${apex})</option>`,
    )
    .join("");
  let showsFootprints = true;

  const lab = kit.mount(root, {
    title: "04 / Cluster inspector",
    subtitle: "test-plateau · 24 × 16",
    tabs: ["Footprints", "Projected tiles"],
    visual: kit.canvas(COLUMNS * 16, ROWS * 16, "Room with the chosen connected block highlighted"),
    controls:
      `<select id="cluster" aria-label="Selected cluster">${options}</select>` +
      kit.check("runs", "Show column runs", true),
    hint: "Compare #1 (grounded clay) and #2 (stone stacked on it), or click any block in the footprint view to cycle overlapping layers.",
    update(mode, ctx) {
      showsFootprints = mode === 0;
      const id = ctx.num("cluster");
      const group = PLATEAU.groups[id - 1];
      if (!group) return;
      const [type, base, apex, cells, capGroup, support, maxSortY] = group;
      const rects = PLATEAU.rects.filter((rect) => rect.clusterId === id);
      const c = ctx.canvas();
      c.canvas.classList.toggle("pickable", showsFootprints);

      if (showsFootprints) {
        c.fillStyle = "#213949";
        c.fillRect(0, 0, c.canvas.width, c.canvas.height);
        for (const [groupType, , groupApex, groupCells] of PLATEAU.groups) {
          c.globalAlpha = 0.35 + groupApex * 0.08;
          fillCells(c, groupCells, FLAT_COLORS[groupType] ?? "#8794a2");
        }
        c.globalAlpha = 1;
        gridLines(c, "#0f1b2980", c.canvas.width, c.canvas.height);
        fillCells(c, cells, "#ffe3a077");
      } else {
        painter.grass(c, c.canvas.width, c.canvas.height);
        const alpha = (clusterId: number | undefined): number => (clusterId === id ? 1 : 0.31);
        painter.tiles(c, PLATEAU.flat, (record) => alpha(record[4]));
        painter.tiles(c, PLATEAU.tiles, (record) => alpha(record[4]));
        c.translate(0, -apex * 8);
      }

      c.strokeStyle = "#ffda80";
      c.lineWidth = 2;
      for (const { x, y, width, height } of rects) c.strokeRect(x, y, width, height);
      if (ctx.checked("runs")) {
        c.fillStyle = "#fff9ce";
        for (const [column, row] of cells) c.fillRect(column * 16 - 9, row * 16 - 16, 2, 16);
      }

      const supportedBy = support ? `#${support}` : base === 0 ? "base at 0" : "air gap";
      ctx.panel(
        `Cluster ${id} · ${type}`,
        [
          ["Cells", cells.length],
          ["Solid Z", `[${base * 8}, ${apex * 8}) px`],
          ["Collider", rects.map(({ width, height }) => `${width} × ${height}`).join(", ")],
          ["Cap group", capGroup],
          ["Supported by", supportedBy],
          ["Max sort Y", maxSortY],
        ],
        `Gold outlines the packed footprint. ${
          showsFootprints
            ? "This is the ground plane. Overlapping floors share space here."
            : `It shifts up by ${apex * 8} pixels to meet the cap.`
        }`,
      );
    },
  });

  const canvas = root.querySelector("canvas");
  const select = root.querySelector<HTMLSelectElement>("#cluster");
  if (!canvas || !select) return;
  canvas.addEventListener("click", (event) => {
    if (!showsFootprints) return;
    const bounds = canvas.getBoundingClientRect();
    const column = Math.floor((COLUMNS * (event.clientX - bounds.left)) / bounds.width) + 1;
    const row = Math.floor((ROWS * (event.clientY - bounds.top)) / bounds.height) + 1;
    const hits = PLATEAU.groups.flatMap(([, , , cells], index) =>
      cells.some(([x, y]) => x === column && y === row) ? [index + 1] : [],
    );
    const next = hits[(hits.indexOf(Number(select.value)) + 1) % hits.length];
    if (next === undefined) return;
    select.value = String(next);
    lab.redraw();
  });
};
