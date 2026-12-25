import { esc } from "./escape-html";

/** Languages understood by {@link highlight}. */
export type CodeLang = "lua" | "glsl" | "text";

// Groups: 1 comment, 2 string, 3 keyword, 4 call, 5 number.
function tokenPattern(comment: string, keywords: string): RegExp {
  return new RegExp(
    `(${comment})|("(?:\\\\.|[^"\\\\])*"|'(?:\\\\.|[^'\\\\])*')|\\b(${keywords})\\b|\\b([A-Za-z_][\\w.:]*)(?=\\s*\\()|\\b(\\d+(?:\\.\\d+)?)\\b`,
    "g",
  );
}

const LUA_TOKENS = tokenPattern(
  "--[^\\n]*",
  "local|function|end|if|then|elseif|else|for|in|do|while|return|and|or|not|nil|true|false|break|ipairs|pairs",
);

const GLSL_TOKENS = tokenPattern("\\/\\/[^\\n]*", "extern|vec2|vec4|number|float|if|return|discard");

/**
 * Insert `<wbr>` break opportunities after `.`, `,`, and `/` inside `<code>` elements.
 *
 * @param html - HTML fragment, typically a table cell.
 * @returns The fragment with breakable inline code.
 */
export function wbrCode(html: string): string {
  return html.replace(
    /<code>([\s\S]*?)<\/code>/g,
    (_match, code: string) => `<code>${code.replace(/([.,/])(?=[^\s<])/g, "$1<wbr>")}</code>`,
  );
}

function tokenClass(match: RegExpMatchArray): string {
  if (match[1]) return "tok-cm";
  if (match[2]) return "tok-st";
  if (match[3]) return "tok-kw";
  return match[4] ? "tok-fn" : "tok-nu";
}

function wrapTokens(code: string, tokens: RegExp): string {
  let out = "";
  let last = 0;
  for (const match of code.matchAll(tokens)) {
    const [token] = match;
    out += `${esc(code.slice(last, match.index))}<span class="${tokenClass(match)}">${esc(token)}</span>`;
    last = match.index + token.length;
  }
  return out + esc(code.slice(last));
}

/**
 * Highlight source code into `.tok-*` spans.
 *
 * @param code - Raw source text.
 * @param lang - Source language; `"text"` only escapes.
 * @returns HTML for the contents of a `<code>` element.
 */
export function highlight(code: string, lang: CodeLang = "lua"): string {
  switch (lang) {
    case "text":
      return esc(code);
    case "lua":
      return wrapTokens(code, LUA_TOKENS);
    case "glsl":
      return wrapTokens(code, GLSL_TOKENS);
  }
}
