import { label, line, rect } from "./svg";
import type { LabInitializer } from "./types";

// The cell already holds clay [0, 2) and stone [5, 6).
const CLAY_TOP = 2;
const STONE = { base: 5, top: 6 } as const;

const stepY = (step: number): number => 216 - step * 16;

/** Chapter 03 lab: whether a proposed interval may join the layers already in a cell. */
export const initLab: LabInitializer = (root, kit) => {
  kit.mount(root, {
    title: "03 / Interval rules",
    subtitle: "One cell · height steps",
    controls:
      kit.range("base", "Base", 0, 7, 2) +
      kit.range("thick", "Thickness", 1, 5, 3) +
      kit.check("float", "Allow floating"),
    hint: "Adjust Base and Thickness to compare flush support at step 2, floating support at step 3, and interval overlap against clay or stone.",
    update(_mode, ctx) {
      const base = ctx.num("base");
      const top = base + ctx.num("thick");
      const overlaps = base < CLAY_TOP || (base < STONE.top && top > STONE.base);
      const supported = base === 0 || base === CLAY_TOP || base === STONE.top || ctx.checked("float");
      const allowed = !overlaps && supported;

      let steps = "";
      for (let step = 0; step <= 12; step++) {
        steps += line(32, stepY(step), 315, stepY(step)) + label(23, stepY(step) + 4, step, "", "end");
      }
      ctx.diagram(
        steps +
          rect(44, stepY(CLAY_TOP), 120, 32, "gold") +
          label(56, 206, "clay") +
          rect(44, stepY(STONE.top), 120, 16, "faint") +
          label(56, 132, "stone") +
          rect(168, stepY(top), 128, (top - base) * 16, allowed ? "green" : "red", 0.32) +
          label(183, stepY(top) + 13, `[${base}, ${top})`) +
          label(47, 238, "existing") +
          label(170, 238, "proposed", "accent"),
        246,
        "Existing clay and stone layers beside the proposed layer",
      );

      const title = overlaps ? "Intersects a solid" : supported ? "Fits here" : "Needs support";
      const copy = overlaps
        ? "Floating only relaxes the support rule. An occupied interval still blocks placement."
        : supported
          ? "A layer occupies the space below its top. Adjacent layers can touch."
          : "The base must sit on zero or meet an existing top.";
      ctx.panel(
        title,
        [
          ["Base", `${base * 8} px`],
          ["Apex", `${top * 8} px`],
          ["Overlaps", overlaps ? "yes" : "no"],
          ["Placement", allowed ? "allowed" : "blocked"],
        ],
        copy,
      );
    },
  });
};
