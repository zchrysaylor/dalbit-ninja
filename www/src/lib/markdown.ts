import type { CollectionEntry } from "astro:content";
import { chapterHref, pad2 } from "./chapters";

function rewriteChapterHref(href: string): string {
  const match = /^\/chapters\/([a-z0-9-]+)(#.*)?$/.exec(href);
  if (!match) return href;
  return `/chapters/${match[1]}.md${match[2] ?? ""}`;
}

function convertInlineFragment(html: string): string {
  return html
    .replace(/<svg\b[\s\S]*?<\/svg>/g, "")
    .replace(/<\/?code>/g, "`")
    .replace(/<\/?strong>/g, "**")
    .replace(/<\/?em>/g, "*")
    .replace(
      /<a\b[^>]*?\bhref="([^"]*)"[^>]*>([\s\S]*?)<\/a>/g,
      (_match, href: string, label: string) => `[${label}](${rewriteChapterHref(href)})`,
    )
    .replaceAll("&lt;", "<")
    .replaceAll("&gt;", ">")
    .replaceAll("&amp;", "&");
}

/**
 * Convert the inline HTML used in chapter copy (`<code>`, `<em>`, `<strong>`, `<a>`) to Markdown,
 * leaving existing backtick code spans untouched and rewriting internal chapter links to `.md`.
 *
 * @param html - Inline HTML fragment or Markdown prose containing inline HTML.
 * @returns Equivalent Markdown with basic entities decoded.
 */
export function inlineMarkdown(html: string): string {
  let out = "";
  let last = 0;
  for (const match of html.matchAll(/`[^`]*`/g)) {
    out += convertInlineFragment(html.slice(last, match.index)) + match[0];
    last = match.index + match[0].length;
  }
  return out + convertInlineFragment(html.slice(last));
}

/**
 * Reduce the inline HTML used in chapter copy to plain text.
 *
 * @param html - Inline HTML fragment.
 * @returns Text without markup, suitable for attributes and link labels.
 */
export function plainText(html: string): string {
  return html
    .replace(/<[^>]+>/g, "")
    .replaceAll("&lt;", "<")
    .replaceAll("&gt;", ">")
    .replaceAll("&amp;", "&");
}

function unescapeJsString(raw: string, quote: '"' | "'"): string {
  if (quote === '"') {
    const parsed: unknown = JSON.parse(`"${raw}"`);
    if (typeof parsed === "string") return parsed;
  }
  return decodeTemplateEscapes(raw);
}

function decodeTemplateEscapes(raw: string): string {
  return raw.replace(
    /\\(?:u\{([0-9a-fA-F]+)\}|u([0-9a-fA-F]{4})|x([0-9a-fA-F]{2})|([\s\S]))/g,
    (_match, braceHex: string | undefined, uHex: string | undefined, xHex: string | undefined, ch: string | undefined) => {
      if (braceHex !== undefined) return String.fromCodePoint(Number.parseInt(braceHex, 16));
      if (uHex !== undefined) return String.fromCharCode(Number.parseInt(uHex, 16));
      if (xHex !== undefined) return String.fromCharCode(Number.parseInt(xHex, 16));
      switch (ch) {
        case "n":
          return "\n";
        case "r":
          return "\r";
        case "t":
          return "\t";
        case "b":
          return "\b";
        case "f":
          return "\f";
        case "v":
          return "\v";
        case "0":
          return "\0";
        case "\n":
          return "";
        default:
          return ch ?? "";
      }
    },
  );
}

/** Read the quoted strings of a (nested) array literal, starting a new row at each `]`. */
function parseRows(literal: string): string[][] {
  const rows: string[][] = [];
  let row: string[] = [];
  for (const match of literal.matchAll(/"((?:\\.|[^"\\])*)"|'((?:\\.|[^'\\])*)'|\]/g)) {
    if (match[1] !== undefined) {
      row.push(unescapeJsString(match[1], '"'));
    } else if (match[2] !== undefined) {
      row.push(unescapeJsString(match[2], "'"));
    } else if (row.length > 0) {
      rows.push(row);
      row = [];
    }
  }
  return rows;
}

function tableMarkdown(headers: string, rows: string): string {
  const line = (cells: readonly string[]): string =>
    `| ${cells.map((cell) => inlineMarkdown(cell).replaceAll("|", "\\|")).join(" | ")} |`;
  const head = parseRows(headers)[0] ?? [];
  return [line(head), line(head.map(() => "---")), ...parseRows(rows).map(line)].join("\n");
}

function codeMarkdown(attributes: string, code: string): string {
  const attribute = (name: string): string | undefined =>
    new RegExp(`\\b${name}="([^"]*)"`).exec(attributes)?.[1];
  const caption = [attribute("label"), attribute("file")]
    .filter((part) => part !== undefined)
    .join(" — ");
  // MDX strips up to two columns of indentation from multi-line attribute expressions.
  const source = decodeTemplateEscapes(code.replace(/\n {1,2}/g, "\n"));
  return `*${caption}*\n\n\`\`\`${attribute("lang") ?? "lua"}\n${source}\n\`\`\``;
}

function proseMarkdown(mdx: string): string {
  const blocks = mdx
    .replace(/^import .*;$/gm, "")
    .replace(
      /<DataTable\s+headers=\{(\[[\s\S]*?\])\}\s*rows=\{(\[[\s\S]*?\])\}\s*\/>/g,
      (_match, headers: string, rows: string) => tableMarkdown(headers, rows),
    )
    .replace(/<Ladder>([\s\S]*?)<\/Ladder>/g, (_match, items: string) =>
      Array.from(
        items.matchAll(/<li>([\s\S]*?)<\/li>/g),
        (item, index) => `${index + 1}. ${(item[1] ?? "").trim()}`,
      ).join("\n"),
    )
    .replace(
      /<Shot\s+name="([^"]*)"\s+alt="([^"]*)"\s*\/>/g,
      (_match, name: string, alt: string) => `![${alt}](/images/${name}.png)`,
    )
    .replace(
      /<(Callout|Fold)\s+(?:title|summary)="([^"]*)"\s*>([\s\S]*?)<\/\1>/g,
      (_match, _tag: string, title: string, body: string) =>
        `**${title}**\n\n${body.trim()}`.replace(/^/gm, "> ").replace(/^> $/gm, ">"),
    );
  const leaked = /<(?:CodeBlock|DataTable|Ladder|Callout|Fold|Shot)\b/.exec(blocks);
  if (leaked) {
    throw new Error(`Unconverted MDX component ${leaked[0]} in Markdown export`);
  }
  return inlineMarkdown(blocks).replace(/\n{3,}/g, "\n\n");
}

function bodyMarkdown(mdx: string): string {
  const codeBlock =
    /<CodeBlock\b((?:(?!code=)[\s\S])*)code=\{`((?:\\[\s\S]|[^`\\])*)`\}([\s\S]*?)\/>/g;
  let out = "";
  let last = 0;
  // Code is split out first so prose rewrites never touch source text.
  for (const match of mdx.matchAll(codeBlock)) {
    const [block, before = "", code = "", after = ""] = match;
    out += proseMarkdown(mdx.slice(last, match.index)) + codeMarkdown(before + after, code);
    last = match.index + block.length;
  }
  return (out + proseMarkdown(mdx.slice(last))).trim();
}

/**
 * Render a chapter as a standalone Markdown document for AI agents and other text clients.
 *
 * @param entry - Chapter collection entry.
 * @param site - Optional Astro `site` origin used to emit a canonical `Source:` URL.
 * @returns Markdown without MDX imports or component tags.
 */
export function chapterMarkdown(entry: CollectionEntry<"chapters">, site?: URL): string {
  const { order, title, topic, leadHtml, refs } = entry.data;
  const sourceLine = site ? `\nSource: ${new URL(chapterHref(order), site).href}\n` : "";
  return `# ${pad2(order)}. ${title}

*${topic}*${sourceLine}
> ${inlineMarkdown(leadHtml)}

${bodyMarkdown(entry.body ?? "")}

## Key files

${refs.map((ref) => `- \`${ref}\``).join("\n")}
`;
}
