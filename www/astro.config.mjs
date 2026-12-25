import { defineConfig } from "astro/config";
import mdx from "@astrojs/mdx";
import sitemap from "@astrojs/sitemap";

export default defineConfig({
  site: "https://dalbit-ninja-www.sacho-worker.workers.dev",
  output: "static",
  trailingSlash: "never",
  devToolbar: { enabled: false },
  integrations: [mdx(), sitemap()],
  markdown: {
    syntaxHighlight: false,
  },
  vite: {
    build: {
      cssMinify: true,
    },
  },
});
