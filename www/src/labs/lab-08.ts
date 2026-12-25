import { curve, dot, hero, label, line, rect } from "./svg";
import type { LabInitializer } from "./types";

const LAUNCH_SPEED = 144;
const GRAVITY = 480;
const BODY = 14;
/** Feet height at which a 14 px body meets the 28 px underside. */
const CEILING_FEET = 14;
const HIT_TIME = (LAUNCH_SPEED - Math.sqrt(LAUNCH_SPEED ** 2 - 2 * GRAVITY * CEILING_FEET)) / GRAVITY;

function feetHeight(t: number, underBridge: boolean): number {
  const z =
    underBridge && t > HIT_TIME
      ? CEILING_FEET - (GRAVITY / 2) * (t - HIT_TIME) ** 2
      : LAUNCH_SPEED * t - (GRAVITY / 2) * t * t;
  return Math.max(0, z);
}

const timeX = (t: number): number => 22 + 490 * t;
const heightY = (z: number): number => 176 - z * 4;

/** Chapter 08 lab: a jump in the open compared with one that meets the bridge's underside. */
export const initLab: LabInitializer = (root, kit) => {
  kit.mount(root, {
    title: "08 / Jump profile",
    subtitle: "Side view · continuous model",
    tabs: ["Open sky", "Under bridge"],
    controls: kit.range("ms", "Time", 0, 600, 300, " ms", 5),
    hint: "Compare Open sky against Under bridge and scrub the time slider to see upward velocity clamp to zero when the 14 px body hits the 28 px underside.",
    update(mode, ctx) {
      const underBridge = mode === 1;
      const t = ctx.num("ms") / 1000;
      const feet = feetHeight(t, underBridge);
      const path = Array.from(
        { length: 121 },
        (_, index) => [timeX(index / 200), heightY(feetHeight(index / 200, underBridge))] as const,
      );
      const ceiling = underBridge
        ? rect(14, 48, 313, 16, "gold") + label(18, 39, "underside 28", "warn")
        : line(14, heightY(24), 326, heightY(24), "faint", "4 4") + label(14, heightY(24) - 7, "24 px");
      ctx.diagram(
        line(14, 176, 327, 176, "green") +
          ceiling +
          line(14, heightY(16), 326, heightY(16), "line", "4 4") +
          label(14, heightY(16) - 7, "16 px") +
          curve(path) +
          rect(timeX(t) - 10, heightY(feet + BODY), 20, BODY * 4) +
          hero(timeX(t), heightY(feet)) +
          dot(timeX(t), heightY(feet)) +
          label(15, 197, "0 s") +
          label(315, 197, "0.60 s", "", "end"),
        205,
        "Feet height over time during a jump",
      );
      ctx.panel(
        underBridge ? "Low ceiling" : "Free jump",
        [
          ["Feet", `${feet.toFixed(1)} px`],
          ["Head", `${(feet + BODY).toFixed(1)} px`],
          ["Peak", underBridge ? "14 px" : "21.6 px"],
          ["Peak time", underBridge ? `${Math.round(HIT_TIME * 1000)} ms` : "300 ms"],
        ],
        underBridge
          ? "At contact the upward speed is cut to zero. Gravity takes over. The box represents body height."
          : "The blue curve tracks feet over time. Launch speed is 144 px/s. Gravity is 480 px/s².",
      );
    },
  });
};
