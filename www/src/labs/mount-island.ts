import { createLabKit } from "./plate";
import { isLabId, loadLab } from "./registry";
import type { LabId } from "./types";

/** Error returned when a `[data-lab]` attribute does not match any registered lab. */
export class UnknownLabIdError extends Error {
  /** Discriminant tag for expected failure handling. */
  readonly _tag = "UnknownLabIdError" as const;

  /**
   * Construct an error for an unrecognized `data-lab` value.
   *
   * @param rawId - The raw `data-lab` attribute value.
   */
  constructor(readonly rawId: string) {
    super(`Unknown lab id "${rawId}"`);
  }
}

/** Error returned when a lab chunk fails to load or initialize. */
export class LabLoadError extends Error {
  /** Discriminant tag for expected failure handling. */
  readonly _tag = "LabLoadError" as const;

  /**
   * Construct an error for a failed lab chunk load or mount.
   *
   * @param labId - The validated lab identifier that failed.
   * @param cause - Underlying dynamic-import or initialization failure.
   */
  constructor(
    readonly labId: LabId,
    override readonly cause: unknown,
  ) {
    super(`Failed to load lab "${labId}"`);
  }
}

/** Result returned by {@link mountLabIsland}. */
export type MountLabResult =
  | { readonly _tag: "ok" }
  | { readonly _tag: "err"; readonly error: UnknownLabIdError | LabLoadError };

/**
 * Mount the lab named by `root.dataset.lab`. Repeat calls are no-ops; a failed mount
 * clears the mounted guard so the caller can retry and returns a typed error value.
 *
 * @param root - Island host element carrying `data-lab`.
 * @returns `{ _tag: "ok" }` on success, or `{ _tag: "err", error }` on boundary/load failure.
 */
export async function mountLabIsland(root: HTMLElement): Promise<MountLabResult> {
  if (root.dataset.mounted !== undefined) return { _tag: "ok" };

  const id = root.dataset.lab ?? "";
  if (!isLabId(id)) {
    return { _tag: "err", error: new UnknownLabIdError(id) };
  }

  root.dataset.mounted = "true";
  try {
    const init = await loadLab(id);
    await init(root, createLabKit());
    return { _tag: "ok" };
  } catch (error) {
    delete root.dataset.mounted;
    return { _tag: "err", error: new LabLoadError(id, error) };
  }
}
