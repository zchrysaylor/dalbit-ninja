/** Canonical list of all 14 interactive lab identifiers. */
export const LAB_IDS = [
  "01",
  "02",
  "03",
  "04",
  "05",
  "06",
  "07",
  "08",
  "09",
  "10",
  "11",
  "12",
  "13",
  "14",
] as const;

/** Valid interactive lab identifiers matching the 14 monograph chapters. */
export type LabId = (typeof LAB_IDS)[number];

/** Semantic status style class for a lab readout heading. */
export type PanelStatus = "" | "ok" | "no";

/** Key-value metric row rendered inside `.read > dl.metrics`. */
export type MetricRow = readonly [label: string, value: string | number];

/** Trusted HTML, for the few readouts that plain text cannot express. */
export interface Markup {
  readonly html: string;
}

/** Scoped DOM and rendering context handed to each lab's `update` callback. */
export interface LabContext {
  /** Read a numeric `<input>` or `<select>` value by element ID scoped to this lab plate. */
  num(id: string): number;
  /** Read a checkbox `<input>` checked state by element ID scoped to this lab plate. */
  checked(id: string): boolean;
  /** Enable or disable an `<input>` control by ID inside this lab plate. */
  setDisabled(id: string, disabled: boolean): void;
  /** Reset and clear the plate's canvas, then return its context. */
  canvas(): CanvasRenderingContext2D;
  /** Render a 340-unit-wide SVG side view inside `.visual`. */
  diagram(content: string, height: number, alt: string): void;
  /** Render the `.read` metrics/explanation panel. */
  panel(title: string | Markup, body: readonly MetricRow[] | Markup, copy: string, status?: PanelStatus): void;
}

/** Configuration passed to `LabKit.mount` to create a matted cotton lab plate. */
export interface LabMountConfig {
  /** Plate title shown on the left of `.frameHead`. */
  readonly title: string;
  /** Subtitle shown on the right of `.frameHead`. */
  readonly subtitle: string;
  /** Mode tabs rendered in `.deck` (omitted or empty leaves out `.deck`). */
  readonly tabs?: readonly string[];
  /** Initial HTML of `.visual`. Labs that call `diagram` leave it out. */
  readonly visual?: string;
  /** Controls HTML rendered inside `.ctrl` (omitted or empty leaves out `.ctrl`). */
  readonly controls?: string;
  /** Explanatory footer caption shown after `Explore`. */
  readonly hint: string;
  /** Render callback invoked initially and on tab click / control input. */
  readonly update: (mode: number, ctx: LabContext) => void;
}

/** Handle returned by `LabKit.mount` for labs with their own buttons or canvas clicks. */
export interface MountedLab {
  /** Force a re-render of the current tab mode. */
  redraw(): void;
  /** Run `handler` when the element with this ID is clicked. */
  onClick(id: string, handler: () => void): void;
}

/** Control-markup builders and mounting API injected into each interactive lab module. */
export interface LabKit {
  /** Render a labeled `<input type="range">` with live `<output>`. */
  range(id: string, label: string, min: number, max: number, value: number, unit?: string, step?: number): string;
  /** Render a labeled `<input type="checkbox">`. */
  check(id: string, label: string, on?: boolean): string;
  /** Render a styled `.action` button. */
  action(id: string, label: string): string;
  /** Render the `<canvas>` returned by `LabContext.canvas`. */
  canvas(width: number, height: number, label: string): string;
  /** Render a playtest screenshot from `public/images/`. */
  shot(name: string, alt: string): string;
  /** Mount a lab plate into `root` and wire tab/input reactivity. */
  mount(root: HTMLElement, config: LabMountConfig): MountedLab;
}

/** Function signature exported by each `www/src/labs/lab-XX.ts` module. */
export type LabInitializer = (root: HTMLElement, kit: LabKit) => void | Promise<void>;
