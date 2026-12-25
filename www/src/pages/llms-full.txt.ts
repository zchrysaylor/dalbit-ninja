import { getCollection } from "astro:content";
import type { APIRoute } from "astro";
import { chapterMarkdown } from "../lib/markdown";

/** Serve the complete 14-chapter guide as a single Markdown document at `/llms-full.txt`. */
export const GET: APIRoute = async ({ site }) => {
  const entries = (await getCollection("chapters")).sort((a, b) => a.data.order - b.data.order);
  const body = entries.map((entry) => chapterMarkdown(entry, site).trim()).join("\n\n---\n\n") + "\n";
  return new Response(body, { headers: { "Content-Type": "text/plain; charset=utf-8" } });
};
