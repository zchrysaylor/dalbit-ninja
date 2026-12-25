import { dot, label, line, rect } from "./svg";
import type { LabInitializer } from "./types";

const DECK = 32;
const UNDERSIDE = 28;
const STEP_UP = 8;

const heightY = (z: number): number => 190 - z * 3.65;

/** Chapter 07 lab: the search limit and the actor's own height gate the bridge deck separately. */
export const initLab: LabInitializer = (root, kit) => {
  kit.mount(root, {
    title: "07 / Point probe",
    subtitle: "x 136 · y 96",
    controls:
      kit.range("cur", "Current Z", 0, 40, 0, " px") +
      kit.range("max", "Search limit", 0, 48, 40, " px") +
      kit.check("deck", "Bridge present", true),
    hint: "Sweep Current Z across the 24 px step-up threshold while Search limit is 40 px, then drop the limit below 32 px to see the two bounds act independently.",
    update(_mode, ctx) {
      const current = ctx.num("cur");
      const limit = ctx.num("max");
      const hasDeck = ctx.checked("deck");
      const inRange = limit >= DECK;
      const canStepUp = current >= DECK - STEP_UP;
      const onDeck = hasDeck && inRange && canStepUp;

      const deck = hasDeck
        ? rect(55, heightY(DECK), 210, 14.6, "gold") +
          label(57, heightY(DECK) - 9, "deck 32", "warn") +
          label(35, heightY(UNDERSIDE) + 17, "underside 28")
        : label(56, 83, "bridge removed");
      ctx.diagram(
        line(16, 190, 322, 190, "green") +
          label(15, 209, "ground 0") +
          deck +
          line(15, heightY(limit), 320, heightY(limit), "blue", "5 4") +
          label(311, heightY(limit) - 6, "limit", "accent", "end") +
          line(180, heightY(current), 180, 190, "faint", "2 3") +
          dot(180, heightY(current)) +
          label(191, heightY(current) - 6, `Z ${current}`, "warn") +
          dot(37, heightY(onDeck ? DECK : 0), "green", 6),
        219,
        "Side view of the ground, bridge deck, search limit and current height",
      );

      const copy = !hasDeck
        ? "The map still supplies the ground."
        : onDeck
          ? "Both height checks pass. The deck is higher than the path."
          : inRange
            ? "The surface-only rule keeps the lower route open."
            : "The limit excludes the top of the deck.";
      ctx.panel(
        onDeck ? "Deck selected" : "Ground selected",
        [
          ["Deck in range", hasDeck ? (inRange ? "yes" : "no") : "—"],
          ["Current Z ≥ 24", canStepUp ? "yes" : "no"],
          ["Floor", onDeck ? "32 px" : "0 px"],
          ["Ceiling", hasDeck && current < UNDERSIDE ? "28 px" : "∞"],
          ["Inside solid", hasDeck && current >= UNDERSIDE && current < DECK ? "yes" : "no"],
        ],
        copy,
      );
    },
  });
};
