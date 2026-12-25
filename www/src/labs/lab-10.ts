import type { LabInitializer } from "./types";

/** Mask height and cap group written by each surface type. 65535 marks walls and void. */
const RECEIVERS = [
  { tab: "Own cap", height: 32, group: 3 },
  { tab: "Other cap", height: 32, group: 4 },
  { tab: "Deck", height: 32, group: 0 },
  { tab: "Ground", height: 0, group: 0 },
  { tab: "Wall", height: 65535, group: 0 },
] as const;

/** Chapter 10 lab: whether a shadow pixel survives the surface-mask test. */
export const initLab: LabInitializer = (root, kit) => {
  kit.mount(root, {
    title: "10 / Receiver test",
    subtitle: "Playtest frame + pixel model",
    tabs: RECEIVERS.map(({ tab }) => tab),
    visual: `${kit.shot("bridge-overhang-shadow", "Player standing at the south edge of the wooden bridge")}<span class="tiny">Navigation scenario · bridge edge</span>`,
    controls: kit.check("proxy", "Project down to ground") + kit.check("covered", "Covered above"),
    hint: "Select different surface types against a shadow targeting height 32, group 3, then enable projection on Ground and toggle Covered above to trace the caster test.",
    update(mode, ctx) {
      const receiver = RECEIVERS[mode];
      if (!receiver) return;
      const { height, group } = receiver;
      const projected = ctx.checked("proxy");
      const targetHeight = projected ? 0 : 32;
      const targetGroup = projected ? 0 : 3;
      ctx.setDisabled("covered", !projected);

      const reason =
        height !== targetHeight
          ? "Height mismatch."
          : targetGroup && group && targetGroup !== group
            ? "The two nonzero groups differ."
            : projected && ctx.checked("covered")
              ? "A surface still covers the original point."
              : "";
      ctx.panel(
        reason ? "Discard pixel" : "Keep pixel",
        [
          ["Target Z / group", `${targetHeight} / ${targetGroup}`],
          ["Mask Z / group", `${height} / ${group}`],
          ["RGBA bytes", [height % 256, Math.floor(height / 256), group, 0].join(" · ")],
        ],
        reason || "The height and group checks pass.",
        reason ? "no" : "ok",
      );
    },
  });
};
