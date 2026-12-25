import type { LabId, LabInitializer } from "./types";

// Literal import() paths let Vite emit one chunk per lab.
const LAB_MODULES: Readonly<Record<LabId, () => Promise<{ readonly initLab: LabInitializer }>>> = {
  "01": () => import("./lab-01"),
  "02": () => import("./lab-02"),
  "03": () => import("./lab-03"),
  "04": () => import("./lab-04"),
  "05": () => import("./lab-05"),
  "06": () => import("./lab-06"),
  "07": () => import("./lab-07"),
  "08": () => import("./lab-08"),
  "09": () => import("./lab-09"),
  "10": () => import("./lab-10"),
  "11": () => import("./lab-11"),
  "12": () => import("./lab-12"),
  "13": () => import("./lab-13"),
  "14": () => import("./lab-14"),
};

/**
 * Check whether an untrusted string names one of the 14 interactive labs.
 *
 * @param value - Candidate lab identifier (typically from `data-lab`).
 * @returns `true` when `value` is a valid {@link LabId}.
 */
export function isLabId(value: string): value is LabId {
  return Object.hasOwn(LAB_MODULES, value);
}

/**
 * Load the initializer for a lab from its own code-split chunk.
 *
 * @param id - Validated lab identifier.
 * @returns The lab's {@link LabInitializer} function.
 */
export async function loadLab(id: LabId): Promise<LabInitializer> {
  const { initLab } = await LAB_MODULES[id]();
  return initLab;
}
