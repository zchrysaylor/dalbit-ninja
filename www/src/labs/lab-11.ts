import { ROUTES } from "./data/routes";
import { SCENE } from "./data/scene";
import { fillCells, gridLines } from "./tiles";
import type { LabInitializer } from "./types";

const TABS = ["Cross", "Climb & cross", "Underpass", "Isolated rock"] as const;
const COPY = [
  "The gap is three cells wide.",
  "Step up the clay stairs first.",
  "This path stays at zero all the way.",
  "The isolated stone has no stairs.",
] as const;
const CLAY_BY_APEX: Readonly<Record<number, string>> = { 1: "#735743", 2: "#91643e", 3: "#ad784d" };

function cellColor(type: string, apex: number): string {
  if (type === "clay") return CLAY_BY_APEX[apex] ?? "#ad784d";
  return type === "stone" ? "#777f98" : "#627f55";
}

/** Chapter 11 lab: recorded A* routes over, under and around the canyon bridge. */
export const initLab: LabInitializer = (root, kit) => {
  kit.mount(root, {
    title: "11 / Route explorer",
    subtitle: "Plan view · Lua A*",
    tabs: TABS,
    visual: `${kit.canvas(336, 224, "Top-down route with start circle and destination square")}<span class="tiny">○ Start &nbsp; □ Goal &nbsp; · Waypoint</span>`,
    controls: kit.check("bridge", "Horizontal bridge", true) + kit.check("rowpath", "List waypoint heights"),
    hint: "Toggle Horizontal bridge off in Cross to see plateau-to-plateau routing fail while Underpass continues cleanly at Z = 0. In Climb & cross, enable List waypoint heights to see which waypoints survive: every stair, but only the turns on the flat.",
    update(mode, ctx) {
      const hasBridge = ctx.checked("bridge");
      const route = ROUTES[mode + (hasBridge ? 0 : TABS.length)];
      if (!route) return;
      const { start, goal, path, cost } = route;
      const found = cost >= 0;
      const points = [start, ...path];

      const c = ctx.canvas();
      c.fillStyle = "#283e42";
      c.fillRect(0, 0, 336, 224);
      for (const [type, apex, cells] of SCENE.groups) fillCells(c, cells, cellColor(type, apex));
      c.fillStyle = "#ca995c";
      if (hasBridge) c.fillRect(112, 80, 48, 32);
      c.fillRect(176, 128, 32, 48);
      gridLines(c, "#17233455", 336, 224);

      c.strokeStyle = "#ffecac";
      c.lineWidth = 2;
      if (path.length) {
        c.beginPath();
        for (const [x, y] of points) c.lineTo(x, y);
        c.stroke();
        c.fillStyle = "#fff9e2";
        for (const [x, y] of points) c.fillRect(x - 2, y - 2, 4, 4);
      }
      c.beginPath();
      c.arc(start[0], start[1], 5, 0, Math.PI * 2);
      c.stroke();
      c.strokeStyle = found ? "#fff" : "#ff9b8b";
      c.strokeRect(goal[0] - 5, goal[1] - 5, 10, 10);

      const heights = path.length
        ? `Z in pixels, including start: ${points.map(([, , z]) => z).join(" → ")}`
        : "No waypoints returned.";
      ctx.panel(
        found ? "Route found" : "No route",
        [
          ["Graph nodes", route.nodes],
          ["Start", start.join(", ")],
          ["Goal", goal.join(", ")],
          ["Waypoints", path.length],
          ["Cost", found ? Number(cost.toFixed(2)) : "—"],
        ],
        ctx.checked("rowpath") ? heights : (COPY[mode] ?? ""),
      );
    },
  });
};
