import { dot, hero, label, line, rect } from "./svg";
import type { LabInitializer } from "./types";

const GROUND_Y = 168;
const SCALE = 1.82;

/** Chapter 02 lab: floor and jump height lift the sprite while its sort key stays on the ground plane. */
export const initLab: LabInitializer = (root, kit) => {
  kit.mount(root, {
    title: "02 / Projection",
    subtitle: "Fixed world point",
    controls: kit.range("apex", "Floor", 0, 6, 4, " steps") + kit.range("jump", "Jump", 0, 24, 0, " px"),
    hint: "Raise the jump slider to see drawY rise by worldZ while world Y (96) and sortY (100) stay pinned to the ground plane.",
    update(_mode, ctx) {
      const apex = ctx.num("apex");
      const jump = ctx.num("jump");
      const elevation = apex * 8;
      const worldZ = elevation + jump;
      const spriteY = GROUND_Y - worldZ * SCALE;
      const floorY = GROUND_Y - elevation * SCALE;
      ctx.diagram(
        line(40, 18, 40, 192, "faint") +
          label(15, 21, "Y ↓") +
          rect(62, GROUND_Y, 146, 26, "faint") +
          line(42, GROUND_Y, 321, GROUND_Y, "faint", "4 3") +
          label(217, 186, "world 96") +
          line(60, GROUND_Y + 4 * SCALE, 205, GROUND_Y + 4 * SCALE, "gold", "3 3") +
          label(64, 213, "sort 100", "warn") +
          rect(62, floorY, 146, 5, "green", 0.5) +
          line(133, spriteY, 133, GROUND_Y, "blue", "3 3") +
          hero(133, spriteY) +
          dot(133, spriteY) +
          line(138, spriteY, 213, spriteY, "blue") +
          label(217, spriteY - 5, `draw ${96 - worldZ}`, "accent") +
          label(64, 15, "(136, 96)") +
          label(216, 15, "+Z ↑"),
        224,
        "Side view of the sprite above its ground position",
      );
      ctx.panel(
        "Cell (9, 7)",
        [
          ["elevation", `${apex} × 8 = ${elevation}`],
          ["worldZ", `${elevation} + ${jump} = ${worldZ}`],
          ["drawY", 96 - worldZ],
          ["sortY", 100],
        ],
        "The green line marks the floor. The gold dot marks the sprite anchor. The dotted gold line is the initial sorting position.",
      );
    },
  });
};
