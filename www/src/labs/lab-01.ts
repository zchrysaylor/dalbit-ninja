import { SCENE } from "./data/scene";
import { gridLines, loadTilePainter, outlineCell } from "./tiles";
import type { LabInitializer } from "./types";

interface Stop {
  readonly title: string;
  readonly x: number;
  readonly y: number;
  readonly floor: number;
  readonly support: string;
  readonly copy: string;
}

const STOPS: readonly Stop[] = [
  {
    title: "The upper route",
    x: 136,
    y: 96,
    floor: 32,
    support: "wooden deck",
    copy: "The planks sit four height steps above the path. The sprite moves up 32 pixels.",
  },
  {
    title: "The lower route",
    x: 136,
    y: 96,
    floor: 0,
    support: "ground",
    copy: "The same point has a second floor. There are 28 pixels of headroom under the boards.",
  },
  {
    title: "Halfway up",
    x: 88,
    y: 152,
    floor: 16,
    support: "clay block",
    copy: "Each step adds 8 pixels. The staircase lets a grounded character climb to the plateau.",
  },
];

function brackets(c: CanvasRenderingContext2D, x: number, y: number): void {
  c.fillStyle = "#ffedaf";
  for (const i of [-1, 1]) {
    for (const j of [-1, 1]) {
      c.fillRect(x + 12 * i, y + 12 * j, 5 * -i, 1);
      c.fillRect(x + 12 * i, y + 12 * j, 1, 5 * -j);
    }
  }
}

/** Chapter 01 lab: one ground point with a floor on the bridge and another beneath it. */
export const initLab: LabInitializer = async (root, kit) => {
  const painter = await loadTilePainter();
  kit.mount(root, {
    title: "01 / The canyon",
    subtitle: "Navigation room · detail",
    tabs: ["On the bridge", "Underneath", "On the steps"],
    visual: kit.canvas(256, 192, "Ninja and two grassy plateaus connected by a bridge"),
    controls: kit.check("guides", "Show cell grid"),
    hint: "Switch between the first two views to watch the draw anchor move vertically while world (x, y) stays fixed.",
    update(mode, ctx) {
      const stop = STOPS[mode];
      if (!stop) return;
      const { x, y, floor } = stop;
      const drawY = y - floor;
      const c = ctx.canvas();
      c.translate(-8, 0);
      painter.grass(c, 288, 208);
      painter.tiles(c, SCENE.flat);
      painter.tiles(c, SCENE.tiles);

      const drawActor = (): void => {
        painter.shadow(c, x, drawY);
        painter.player(c, x, drawY);
      };
      const underBridge = floor === 0;
      if (underBridge) drawActor();
      painter.decks(c);
      if (!underBridge) drawActor();

      if (ctx.checked("guides")) {
        gridLines(c, "#0c152c50", 288, 192);
        outlineCell(c, "#feea96", Math.floor(x / 16) * 16, Math.floor(y / 16) * 16);
      }
      brackets(c, x, drawY - 5);
      ctx.panel(
        stop.title,
        [
          ["World x, y", `${x}, ${y}`],
          ["Floor", `${floor} px`],
          ["Draw anchor Y", `${y} − ${floor} = ${drawY}`],
          ["Support", stop.support],
        ],
        stop.copy,
      );
    },
  });
};
