import type { LabInitializer, MetricRow } from "./types";

interface Reading {
  readonly tab: string;
  readonly title: string;
  readonly rows: readonly MetricRow[];
  readonly copy: string;
}

const READINGS: readonly Reading[] = [
  {
    tab: "Position",
    title: "Read the feet",
    rows: [
      ["Ground sort Y", 110],
      ["Absolute Z", 32],
      ["Projected baseline", 78],
    ],
    copy: "At world Y 106, add 4 for sorting. Subtract 32 from that baseline to get 78. The sprite anchor itself draws at 74.",
  },
  {
    tab: "Order",
    title: "Read the merge",
    rows: [
      ["Draw index", "#81"],
      ["Primary", 128.001],
      ["Secondary", 110],
    ],
    copy: "The first line reports index, reason, Y and Z. The second shows both keys and the support ID.",
  },
  {
    tab: "Support",
    title: "Read the floor",
    rows: [
      ["Reason", "support"],
      ["Cluster", 3],
      ["Cluster max", 128],
    ],
    copy: "Cluster 3 ends at 128. Adding 0.001 places this character after the supporting surface.",
  },
];

/** Chapter 14 lab: how to read the two-line overlay from `dbg.drawSortInspector`. */
export const initLab: LabInitializer = (root, kit) => {
  kit.mount(root, {
    title: "14 / Debug inspector",
    subtitle: "Playtest · test-plateau",
    tabs: READINGS.map(({ tab }) => tab),
    visual: kit.shot("debug-inspector", "In-game debug labels on a stacked grass terrace"),
    controls: kit.check("zoom", "Magnify player label", true),
    hint: "Switch tabs to inspect position, sort keys, and support metadata from the two-line overlay; toggle magnification to inspect the label directly.",
    update(mode, ctx) {
      const reading = READINGS[mode];
      if (!reading) return;
      root.querySelector(".visual")?.classList.toggle("zoomed", ctx.checked("zoom"));
      ctx.panel(reading.title, reading.rows, reading.copy);
    },
  });
};
