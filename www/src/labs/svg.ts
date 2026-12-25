import { esc } from "../lib/escape-html";

/** CSS color tokens used by the side-view diagrams. */
export type InkColor = "line" | "accent" | "blue" | "gold" | "green" | "red" | "faint";

type TextClass = "" | "accent" | "warn";

/** Straight stroke, dashed when `dash` is given. */
export function line(x: number, y: number, u: number, v: number, color: InkColor = "line", dash = "none"): string {
  return `<path d="M${x} ${y}L${u} ${v}" stroke="var(--${color})" stroke-width="1.5" stroke-dasharray="${dash}"/>`;
}

/** Outlined rectangle with a translucent fill. */
export function rect(x: number, y: number, w: number, h: number, color: InkColor = "blue", opacity = 0.19): string {
  return `<rect x="${x}" y="${y}" width="${w}" height="${h}" fill="var(--${color})" fill-opacity="${opacity}" stroke="var(--${color})"/>`;
}

export function label(
  x: number,
  y: number,
  text: string | number,
  cls: TextClass = "",
  anchor: "start" | "end" = "start",
): string {
  return `<text x="${x}" y="${y}" text-anchor="${anchor}" class="${cls}">${esc(text)}</text>`;
}

export function dot(x: number, y: number, color: InkColor = "gold", r = 4): string {
  return `<circle cx="${x}" cy="${y}" r="${r}" fill="var(--${color})"/>`;
}

/** Open polyline through `points`. */
export function curve(points: readonly (readonly [x: number, y: number])[]): string {
  const path = points.map(([x, y], index) => `${index ? "L" : "M"}${x} ${y}`).join("");
  return `<path d="${path}" fill="none" stroke="var(--blue)" stroke-width="2"/>`;
}

/** The player sprite at double size, with its draw anchor at (x, y). */
export function hero(x: number, y: number): string {
  return `<svg x="${x - 24}" y="${y - 38}" width="48" height="48" viewBox="0 0 24 24" overflow="hidden"><image href="/images/player.png" width="24" height="24" style="image-rendering:pixelated"/></svg>`;
}
