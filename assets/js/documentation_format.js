import {format} from "prettier/standalone"
import babel from "prettier/plugins/babel"
import estree from "prettier/plugins/estree"
import html from "prettier/plugins/html"
import postcss from "prettier/plugins/postcss"

const plugins = [babel, estree, html, postcss]

export async function formatDocumentationCode(code) {
  if (!code.trim() || code.length > 100_000) return code

  if (/^(?:npm|npx|pnpm|yarn|cd)\s/.test(code.trim())) {
    // Split flattened command sequences only at a recognizable next command.
    return code.replace(/ +(?=(?:npm (?:install|run|create)|npx |pnpm |yarn |cd )\b)/g, "\n")
  }

  const parsers = /^\s*[{[]/.test(code) ? ["json", "babel"] : ["babel"]
  if (/^\s*</.test(code)) parsers.push("html")
  if (/^[\s.#@\w-]+\{/.test(code)) parsers.push("css")
  for (const parser of parsers) {
    try {
      return (await format(code, {parser, plugins, printWidth: 90, tabWidth: 2})).trimEnd()
    } catch {
      // Other languages keep their original whitespace.
    }
  }
  return code
}
