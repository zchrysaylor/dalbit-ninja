import { CAP_MASK_NAMES } from "./data/atlas";
import { findQuad, loadTilePainter } from "./tiles";
import type { LabInitializer } from "./types";

const NAMES = ["NW", "N", "NE", "W", "Center", "E", "SW", "S", "SE"] as const;
const CENTER = 4;
// Offsets in mask-bit order: 1 north, 2 east, 4 south, 8 west.
const CARDINALS = [
  [0, -1],
  [1, 0],
  [0, 1],
  [-1, 0],
] as const;
// In the order tileRules.classifyCapTile checks them.
const DIAGONALS = [
  { name: "NW", dx: -1, dy: -1 },
  { name: "NE", dx: 1, dy: -1 },
  { name: "SW", dx: -1, dy: 1 },
  { name: "SE", dx: 1, dy: 1 },
] as const;
type Corner = (typeof DIAGONALS)[number];

/** `tileRules.classifyCapTile` for one cell, where `filled` reports its neighbors by offset. */
function classify(filled: (dx: number, dy: number) => boolean) {
  const bits = CARDINALS.map(([dx, dy], bit) => (filled(dx, dy) ? 1 << bit : 0));
  const mask = bits.reduce((sum, bit) => sum + bit, 0);
  const lookup = CAP_MASK_NAMES[mask] ?? "";
  const missing = DIAGONALS.filter(({ dx, dy }) => filled(0, dy) && filled(dx, 0) && !filled(dx, dy));
  // A full cell has whole-tile art for its first inner corner. Every other one is a quarter cut.
  const [first] = missing;
  const whole = mask === 15 && first ? first : undefined;
  const cuts: readonly Corner[] = whole ? missing.slice(1) : missing;
  return { bits, mask, lookup, missing, cuts, quad: whole ? `capXc${whole.name}` : lookup };
}

/** Chapter 05 lab: a 3 × 3 patch of cap cells classified from their neighbors. */
export const initLab: LabInitializer = async (root, kit) => {
  const painter = await loadTilePainter();
  const active = NAMES.map((_, index) => index !== 0);
  const cells = NAMES.map(
    (name, index) => `<button type="button" aria-label="${name} tile" ${index === CENTER ? "disabled" : ""}></button>`,
  ).join("");

  const lab = kit.mount(root, {
    title: "05 / Cap classifier",
    subtitle: "Sod · 3 × 3",
    visual: `<div class="matrix">${cells}</div>`,
    controls:
      kit.action("fill", "Fill all") + kit.action("single", "Isolate center") + kit.check("dark", "Sod variant 2"),
    hint: "Fill all nine cells, then toggle one diagonal off to swap in an inner-corner tile while the mask stays 15. Toggle a second diagonal, or a cardinal side as well, to add quarter cuts.",
    update(_mode, ctx) {
      const tileset = ctx.checked("dark") ? "cap.sodDark" : "cap.sod";
      root.querySelectorAll<HTMLButtonElement>(".matrix button").forEach((button, index) => {
        const x = index % 3;
        const y = Math.floor(index / 3);
        const filled = (dx: number, dy: number): boolean =>
          x + dx >= 0 && x + dx < 3 && (active[(y + dy) * 3 + x + dx] ?? false);
        const { bits, mask, lookup, missing, cuts, quad } = classify(filled);

        button.setAttribute("aria-pressed", String(active[index]));
        if (active[index]) {
          const canvas = document.createElement("canvas");
          canvas.width = canvas.height = 16;
          button.replaceChildren(canvas);
          const c = canvas.getContext("2d");
          if (c) {
            painter.tile(c, 0, 0, tileset, quad);
            for (const { name, dx, dy } of cuts) painter.tile(c, dx < 0 ? 0 : 8, dy < 0 ? 0 : 8, tileset, `turn${name}`);
          }
        } else {
          button.textContent = NAMES[index] ?? "";
        }

        if (index !== CENTER) return;
        ctx.panel(
          { html: `<code>${quad}</code>` },
          [
            ["N · E · S · W", bits.join(" + ")],
            ["Mask", mask],
            ["First lookup", lookup],
            ["Sheet", tileset],
            ["Atlas x, y", (findQuad(tileset, quad) ?? []).slice(0, 2).join(", ")],
            ["Quarter cuts", cuts.map(({ name }) => `turn${name}`).join(", ") || "none"],
          ],
          missing.length
            ? `An inner corner turns at ${missing.map(({ name }) => name).join(", ")}, where both sides connect but the diagonal is empty.`
            : mask === 15
              ? "All eight neighbors connect."
              : "No inner corners here. The four cardinal neighbors decide the tile.",
        );
      });
    },
  });

  root.querySelectorAll<HTMLButtonElement>(".matrix button").forEach((button, index) => {
    button.addEventListener("click", () => {
      active[index] = !active[index];
      lab.redraw();
    });
  });
  lab.onClick("fill", () => {
    active.fill(true);
    lab.redraw();
  });
  lab.onClick("single", () => {
    active.fill(false);
    active[CENTER] = true;
    lab.redraw();
  });
};
