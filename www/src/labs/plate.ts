import { esc } from "../lib/escape-html";
import type { LabContext, LabKit, LabMountConfig, Markup, MetricRow, MountedLab } from "./types";

/**
 * Create the control-markup builders and mounting API handed to a lab initializer.
 *
 * @returns Shared `LabKit` control builders and `mount` entrypoint.
 */
export function createLabKit(): LabKit {
  return { range, check, action, canvas, shot, mount };
}

function range(id: string, label: string, min: number, max: number, value: number, unit = "", step = 1): string {
  const safeId = esc(id);
  return `<label>${esc(label)}<output id="${safeId}Out" aria-hidden="true"></output><input type="range" id="${safeId}" aria-label="${esc(label)}" min="${min}" max="${max}" value="${value}" step="${step}" data-unit="${esc(unit)}"></label>`;
}

function check(id: string, label: string, on = false): string {
  return `<label class="check"><input type="checkbox" id="${esc(id)}" ${on ? "checked" : ""}>${esc(label)}</label>`;
}

function action(id: string, label: string): string {
  return `<button type="button" class="action" id="${esc(id)}">${esc(label)}</button>`;
}

function canvas(width: number, height: number, label: string): string {
  return `<canvas width="${width}" height="${height}" role="img" aria-label="${esc(label)}"></canvas>`;
}

function shot(name: string, alt: string): string {
  return `<img src="/images/${esc(name)}.png" width="648" height="432" alt="${esc(alt)}">`;
}

function isMarkup(body: readonly MetricRow[] | Markup): body is Markup {
  return "html" in body;
}

function metrics(rows: readonly MetricRow[]): string {
  return `<dl class="metrics">${rows.map(([key, value]) => `<div><dt>${esc(key)}</dt><dd>${esc(value)}</dd></div>`).join("")}</dl>`;
}

function mount(root: HTMLElement, config: LabMountConfig): MountedLab {
  const titleId = `labTitle-${esc(root.dataset.lab ?? "00")}`;
  const deck = config.tabs?.length
    ? `<div class="deck" role="group" aria-label="Lab modes">${config.tabs.map((tab) => `<button type="button">${esc(tab)}</button>`).join("")}</div>`
    : "";
  root.innerHTML = `<figure class="figure" aria-labelledby="${titleId}"><div class="frameHead"><span id="${titleId}">${esc(config.title)}</span><span>${esc(config.subtitle)}</span></div>
 ${deck}
 <div class="stage"><div class="visual">${config.visual ?? ""}</div><div class="read"></div></div>
 ${config.controls ? `<div class="ctrl">${config.controls}</div>` : ""}<figcaption class="note"><b>Explore</b> &nbsp;${esc(config.hint)}</figcaption></figure>`;

  const context = createContext(root);
  const tabs = root.querySelectorAll<HTMLButtonElement>(".deck button");
  let mode = 0;

  const redraw = (): void => {
    tabs.forEach((tab, index) => tab.setAttribute("aria-pressed", String(mode === index)));
    syncOutputs(root);
    config.update(mode, context);
  };

  tabs.forEach((tab, index) => {
    tab.addEventListener("click", () => {
      mode = index;
      redraw();
    });
  });
  // Attach to the rendered <figure> so replacing root.innerHTML on a retry discards old listeners.
  requireElement(root, "figure.figure").addEventListener("input", redraw);
  redraw();

  return {
    redraw,
    onClick(id, handler) {
      requireElement(root, `#${id}`).addEventListener("click", handler);
    },
  };
}

function createContext(root: HTMLElement): LabContext {
  const visual = requireElement(root, ".visual");
  const read = requireElement(root, ".read");
  return {
    num: (id) => Number(controlById(root, id).value),
    checked(id) {
      const control = controlById(root, id);
      return control instanceof HTMLInputElement && control.checked;
    },
    setDisabled(id, disabled) {
      controlById(root, id).disabled = disabled;
    },
    canvas() {
      const context = visual.querySelector("canvas")?.getContext("2d");
      if (!context) throw new Error("Lab plate has no 2D canvas");
      context.resetTransform();
      context.clearRect(0, 0, context.canvas.width, context.canvas.height);
      context.imageSmoothingEnabled = false;
      return context;
    },
    diagram(content, height, alt) {
      visual.innerHTML = `<svg role="img" aria-label="${esc(alt)}" viewBox="0 0 340 ${height}">${content}</svg>`;
    },
    panel(title, body, copy, status = "") {
      const text = typeof title === "string" ? esc(title) : title.html;
      const heading = status ? `<span class="${status}">${text}</span>` : text;
      read.innerHTML = `<div class="read-title" aria-live="polite" aria-atomic="true">${heading}</div>${isMarkup(body) ? body.html : metrics(body)}<p>${esc(copy)}</p>`;
    },
  };
}

function syncOutputs(root: HTMLElement): void {
  root.querySelectorAll<HTMLInputElement>(".ctrl input[type=range]").forEach((input) => {
    requireElement(root, `#${input.id}Out`).textContent = input.value + (input.dataset.unit ?? "");
  });
}

function requireElement(root: HTMLElement, selector: string): HTMLElement {
  const element = root.querySelector(selector);
  if (element instanceof HTMLElement) return element;
  throw new Error(`Lab plate is missing "${selector}"`);
}

function controlById(root: HTMLElement, id: string): HTMLInputElement | HTMLSelectElement {
  const element = requireElement(root, `#${id}`);
  if (element instanceof HTMLInputElement || element instanceof HTMLSelectElement) return element;
  throw new Error(`Lab control "#${id}" is not an <input> or <select>`);
}
