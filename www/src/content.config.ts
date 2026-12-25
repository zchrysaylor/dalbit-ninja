import { defineCollection, z } from "astro:content";
import { glob } from "astro/loaders";
import { LAB_IDS } from "./labs/types";

const chapters = defineCollection({
  loader: glob({ pattern: "**/*.mdx", base: "./src/content/chapters" }),
  schema: z.object({
    /** 1-based chapter index (1..14). */
    order: z.number().int().min(1).max(14),
    /** Short title used in page titles, `llms.txt`, and Markdown twins. */
    title: z.string(),
    /** Section eyebrow label shown in `.chapter-meta`. */
    topic: z.string(),
    /** Display headline HTML (may contain `<em>` and `&amp;` markup). */
    headlineHtml: z.string(),
    /** Introductory lead paragraph HTML (may contain `<code>`/`<em>`). */
    leadHtml: z.string(),
    /** Lab identifier matching a key in `LAB_IDS` (e.g. `"01"`..`"14"`). */
    labId: z.enum(LAB_IDS),
    /** Key repository source files rendered in `.refs`. */
    refs: z.array(z.string()),
  }),
});

/** Astro content collections for the Dalbit Ninja site. */
export const collections = { chapters };
