import { CLIFF_TILES, FIRST_FRAME_X, SORT_FRAMES } from "./data/cliff";
import { loadTilePainter } from "./tiles";
import type { LabInitializer } from "./types";

const LAST_FRAME_X = FIRST_FRAME_X + SORT_FRAMES.length - 1;
/** The sprite cell is 24 px wide, with 2 px of blank margin trimmed from each side. */
const HALF_WIDTH = 10;
/** Left edge of the stone column. */
const BORDER_X = 128;

/** Chapter 09 lab: the merged draw stream as the player crosses a column border pixel by pixel. */
export const initLab: LabInitializer = async (root, kit) => {
  const painter = await loadTilePainter();
  kit.mount(root, {
    title: "09 / Draw order",
    subtitle: "Lua sorter · selected entries",
    visual: `${kit.canvas(144, 112, "Player approaches the border between clay and stone")}<span class="tiny">Clay 8 px &nbsp; / &nbsp; Stone 32 px</span>`,
    controls: kit.range("pos", "Player X", FIRST_FRAME_X, LAST_FRAME_X, BORDER_X - HALF_WIDTH, " px") + kit.check("bounds", "Sprite bounds", true),
    hint: "Step Player X from 118 to 119 to watch the sprite cross the x = 128 column border and move behind the stone cap in the merge trace.",
    update(_mode, ctx) {
      const x = ctx.num("pos");
      const frame = SORT_FRAMES[x - FIRST_FRAME_X];
      const player = frame?.find(([, kind]) => kind === "vessel");
      if (!frame || !player) return;

      const c = ctx.canvas();
      c.translate(-56, -54);
      painter.grass(c, 208, 176);
      // Draw indices count both streams, so dynamic entries slot between the static tiles.
      const actors = new Map(
        frame.filter(([, kind]) => kind === "vessel" || kind === "shadow").map(([index, kind]) => [index, kind]),
      );
      let index = 1;
      const drawActors = (): void => {
        for (let kind = actors.get(index); kind; kind = actors.get(++index)) {
          if (kind === "vessel") painter.player(c, x, 112);
          else painter.shadow(c, x, 112);
        }
      };
      for (const [tileX, tileY, tileset, quad] of CLIFF_TILES) {
        drawActors();
        painter.tile(c, tileX, tileY, tileset, quad);
        index++;
      }
      drawActors();

      if (ctx.checked("bounds")) {
        c.strokeStyle = "#ffdf83";
        c.strokeRect(x - HALF_WIDTH - 0.5, 97.5, HALF_WIDTH * 2 + 1, 19);
        c.fillStyle = "#ffecac";
        for (let y = 58; y < 166; y += 4) c.fillRect(BORDER_X, y, 1, 2);
      }

      const rows = frame
        .map(([, kind, key, depth]) => {
          const name = kind === "vessel" ? '<span class="gold">player</span>' : kind;
          return `<tr><td>${name}</td><td>${key}</td><td>${depth}</td></tr>`;
        })
        .join("");
      ctx.panel(
        player[4] === "behind" ? "Behind the stone" : "Above the clay",
        { html: `<table><thead><tr><th>Entry</th><th>Key</th><th>Depth</th></tr></thead><tbody>${rows}</tbody></table>` },
        `Right edge ${x + HALF_WIDTH} px. ${
          x + HALF_WIDTH <= BORDER_X
            ? "No overlap with the next column."
            : `Overlap of ${x + HALF_WIDTH - BORDER_X} px. The cliff now limits the player’s key.`
        }`,
      );
    },
  });
};
