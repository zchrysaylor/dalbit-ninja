import { curve, dot, label, line, rect } from "./svg";
import type { LabInitializer } from "./types";

const PLATEAU = 32;
const LAUNCH = 35;
const TARGET = 5;
const RUN = 40;

const travelX = (s: number): number => 99 + s * 5.25;
const heightY = (z: number): number => 182 - z * 3.85;

function shotHeight(pastRim: number, downhill: boolean): number {
  return downhill ? LAUNCH - (LAUNCH - TARGET) * (Math.max(0, pastRim) / RUN) ** 2 : LAUNCH;
}

/** Chapter 12 lab: a downhill arc fitted past the rim, compared with a level shot. */
export const initLab: LabInitializer = (root, kit) => {
  kit.mount(root, {
    title: "12 / Flight profile",
    subtitle: "Worked example · side view",
    tabs: ["Downhill", "Level"],
    controls: kit.range("travel", "Past rim", -16, RUN, 8, " px"),
    hint: "Compare Downhill and Level flight while sliding Past rim (notice at 20 px—half the 40 px run—the quadratic curve has dropped one quarter of its 30 px total loss).",
    update(mode, ctx) {
      const downhill = mode === 0;
      const travel = ctx.num("travel");
      const z = shotHeight(travel, downhill);
      const floor = travel < 0 ? PLATEAU : 0;
      const path = Array.from(
        { length: 57 },
        (_, index) => [travelX(index - 16), heightY(shotHeight(index - 16, downhill))] as const,
      );
      ctx.diagram(
        rect(10, heightY(PLATEAU), 89, PLATEAU * 3.85, "green") +
          line(10, 182, 330, 182, "green") +
          line(99, 16, 99, 182, "faint", "4 3") +
          label(105, 23, "rim") +
          label(18, 96, "32 px") +
          label(175, 200, "40 px run") +
          curve(path) +
          line(travelX(travel), heightY(z), travelX(travel), heightY(floor), "gold", "3 3") +
          dot(travelX(travel), heightY(z), "gold", 5) +
          dot(travelX(travel), heightY(floor), "faint", 3) +
          dot(309, heightY(TARGET), "red", 3),
        212,
        "Projectile height past the plateau rim",
      );
      ctx.panel(
        downhill ? "Quadratic drop" : "Constant height",
        [
          ["After clearance", `${Math.max(0, travel)} px`],
          ["World Z", `${z.toFixed(2)} px`],
          ["Drop", `${(LAUNCH - z).toFixed(2)} px`],
          ["Gap to floor", `${(z - floor).toFixed(2)} px`],
        ],
        travel < 0
          ? "The shot is still over the launch plateau."
          : "The red point is a target at Z = 5. The dotted line measures height over the floor.",
      );
    },
  });
};
