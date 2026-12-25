import { getCollection } from "astro:content";
import type { APIRoute, GetStaticPaths, InferGetStaticPropsType } from "astro";
import { chapterMarkdown } from "../../lib/markdown";

/** Generate one Markdown twin per chapter. */
export const getStaticPaths = (async () => {
  const entries = await getCollection("chapters");
  return entries.map((entry) => ({ params: { slug: entry.id }, props: { entry } }));
}) satisfies GetStaticPaths;

/** Serve a chapter as plain Markdown at `/chapters/<slug>.md`. */
export const GET: APIRoute<InferGetStaticPropsType<typeof getStaticPaths>> = ({ props, site }) =>
  new Response(chapterMarkdown(props.entry, site), {
    headers: { "Content-Type": "text/markdown; charset=utf-8" },
  });
