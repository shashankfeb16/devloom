import {DOMParser as ProseMirrorDOMParser, Fragment, Schema, Slice} from "prosemirror-model"
import {EditorState, NodeSelection, Selection, TextSelection} from "prosemirror-state"
import {EditorView} from "prosemirror-view"
import {history, undo, redo} from "prosemirror-history"
import {keymap} from "prosemirror-keymap"
import {baseKeymap, setBlockType, splitBlockAs, toggleMark} from "prosemirror-commands"
import {bindDocumentationAppearance} from "./documentation_appearance"
import {acceptsImage, documentationLink, documentURL, normalizeDocumentationHTML, publicImageURL} from "./documentation_paste"
import {formatDocumentationCode} from "./documentation_format"

const formatTags = {italic: "em", underline: "u", strike: "s", code: "code", sub: "sub", sup: "sup"}
const formats = [["strong", "**", "**"], ...Object.entries(formatTags).map(([name, tag]) => [name, `<${tag}>`, `</${tag}>`])]
const storedLink = /<a href="([^"\n]+)">([^\n]*?)<\/a>/
const markdownLink = /(?<!!)\[([^\]\n]+)\]\(((?:https?:\/\/|#)[^\s)]+)\)/
const inlineParts = [
  /<a href="[^"\n]+">[^\n]*?<\/a>/.source,
  markdownLink.source,
  /<br>/.source,
  /\*\*[^*\n]+\*\*/.source,
  /(?<!\w)__[^_\n]+__(?!\w)/.source,
  /(?<!\*)\*[^*\n]+\*(?!\*)/.source,
  /\x60[^\x60\n]+\x60/.source,
  ...Object.values(formatTags).map(tag => `<${tag}>.*?</${tag}>`),
  /@\{[^{}\s]+@[^{}\s]+\}/.source
]
const inlinePattern = new RegExp(`(${inlineParts.join("|")})`, "g")

const line = (tag, rules, attrs = {}) => ({
  group: "block", content: "inline*", parseDOM: rules.map(tag => ({tag})),
  toDOM: () => [tag, attrs, 0]
})
const listLine = name => ({
  ...line("div", []),
  attrs: {indent: {default: 0}},
  parseDOM: [{tag: `div.dl-${name}`, getAttrs: dom => ({indent: Math.max(0, Math.min(4, Number(dom.dataset.listIndent) || 0))})}],
  toDOM: node => ["div", {class: `dl-${name} dl-indent-${node.attrs.indent}`, "data-list-indent": node.attrs.indent}, 0]
})
const headingTags = ["h2", "h3", "h4", "h5", "h6"]
const imageMarker = /^\[\[image:([a-f0-9]{32})\]\]$/
const remoteImageMarker = /^\[\[image-url:([^|\]]+)\|([^\]]*)\]\]$/

function remoteImageAttrs(raw) {
  const marker = raw.match(remoteImageMarker)
  const markdown = raw.match(/^!\[([^\]]*)\]\((https:\/\/[^\s]+)\)$/)
  try {
    const src = publicImageURL(marker ? decodeURIComponent(marker[1]) : markdown?.[2])
    const alt = marker ? decodeURIComponent(marker[2]) : markdown?.[1] ?? ""
    return src ? {src, alt: alt.slice(0, 200)} : null
  } catch {
    return null
  }
}
const schema = new Schema({
  nodes: {
    doc: {content: "block+"},
    paragraph: line("p", ["p"]),
    hard_break: {inline: true, group: "inline", selectable: false,
      parseDOM: [{tag: "br"}], toDOM: () => ["br"]},
    heading: {
      ...line("h3", []),
      attrs: {level: {default: 3}},
      parseDOM: ["h1", ...headingTags].map(tag => ({tag, attrs: {level: Math.max(2, Number(tag[1]))}})),
      toDOM: node => [`h${node.attrs.level}`, 0]
    },
    bullet: listLine("bullet"),
    numbered: listLine("numbered"),
    task: listLine("task"),
    divider: {group: "block", atom: true, parseDOM: [{tag: "hr"}], toDOM: () => ["hr", {class: "dl-doc-divider"}]},
    code_block: {
      group: "block", content: "text*", marks: "", code: true, defining: true,
      parseDOM: [{tag: "pre", preserveWhitespace: "full"}],
      toDOM: () => ["pre", {class: "dl-code-block"}, ["code", 0]]
    },
    doc_image: {
      group: "block", atom: true, attrs: {key: {default: null}, src: {default: null}, alt: {default: ""}},
      parseDOM: [
        {tag: "figure[data-doc-inline-key]", getAttrs: element =>
          /^[a-f0-9]{32}$/.test(element.dataset.docInlineKey) ? {key: element.dataset.docInlineKey} : false},
        {tag: "figure[data-doc-remote-src]", getAttrs: element => {
          const src = publicImageURL(element.dataset.docRemoteSrc)
          return src ? {src, alt: (element.dataset.docAlt || "").slice(0, 200)} : false
        }}
      ],
      toDOM: node => node.attrs.key
        ? ["figure", {"data-doc-inline-key": node.attrs.key}]
        : ["figure", {"data-doc-remote-src": node.attrs.src, "data-doc-alt": node.attrs.alt}]
    },
    table: {group: "block", content: "table_row+", isolating: true, parseDOM: [{tag: "table"}],
      toDOM: () => ["div", {class: "dl-editor-table"}, ["table", {class: "dl-body-table"}, ["tbody", 0]]]},
    table_row: {content: "table_cell+", parseDOM: [{tag: "tr"}], toDOM: () => ["tr", 0]},
    table_cell: {content: "inline*", isolating: true, parseDOM: [{tag: "td"}, {tag: "th"}], toDOM: () => ["td", 0]},
    mention: {
      inline: true, group: "inline", atom: true,
      attrs: {email: {}},
      leafText: node => `@{${node.attrs.email}}`,
      parseDOM: [{tag: "span[data-mention-email]", getAttrs: dom => ({email: dom.dataset.mentionEmail})}],
      toDOM: node => ["span", {class: "dl-mention", "data-mention-email": node.attrs.email}, `@${node.attrs.email}`]
    },
    text: {group: "inline"}
  },
  marks: {
    link: {
      attrs: {href: {}},
      inclusive: false,
      parseDOM: [{tag: "a[href]", getAttrs: element => {
        const href = documentationLink(element.getAttribute("href"))
        return href ? {href} : false
      }}],
      toDOM: mark => ["a", mark.attrs.href.startsWith("#")
        ? {href: mark.attrs.href}
        : {href: mark.attrs.href, target: "_blank", rel: "noopener noreferrer"}, 0]
    },
    strong: {parseDOM: [{tag: "strong"}, {tag: "b"}, {
      style: "font-weight", getAttrs: weight => /^(?:bold|bolder|[6-9]\d{2})$/.test(weight) ? null : false
    }], toDOM: () => ["strong", 0]},
    ...Object.fromEntries(Object.entries(formatTags).map(([name, tag]) => [
      name, {parseDOM: [{tag}], toDOM: () => [tag, 0], excludes: name === "sub" || name === "sup" ? "sub sup" : name}
    ]))
  }
})

function readInline(value, marks = []) {
  return value.split(inlinePattern).filter(Boolean).flatMap(part => {
    if (part === "<br>") return schema.nodes.hard_break.create()
    if (/^__[^_\n]+__$/.test(part)) {
      return readInline(part.slice(2, -2), [...marks, schema.mark("strong")])
    }
    const stored = part.match(storedLink)
    const markdown = !stored && part.match(markdownLink)
    if (stored?.[0] === part || markdown?.[0] === part) {
      let href = null
      try {
        href = documentationLink(stored ? decodeURIComponent(stored[1]) : markdown[2])
      } catch {
        // An invalid encoded link is left as text.
      }
      if (href) return readInline(stored ? stored[2] : markdown[1], [...marks, schema.mark("link", {href})])
    }
    if (/^@\{[^{}\s]+@[^{}\s]+\}$/.test(part)) {
      return schema.nodes.mention.create({email: part.slice(2, -1)})
    }
    for (const [name, open, close] of formats) {
      if (part.startsWith(open) && part.endsWith(close) && part.length > open.length + close.length) {
        return readInline(part.slice(open.length, -close.length), [...marks, schema.mark(name)])
      }
    }
    if (part.startsWith("*") && part.endsWith("*") && part.length > 2) {
      return readInline(part.slice(1, -1), [...marks, schema.mark("italic")])
    }
    if (/^\x60[^\x60\n]+\x60$/.test(part)) {
      return schema.text(part.slice(1, -1), [...marks, schema.mark("code")])
    }
    return schema.text(part, marks)
  })
}
const prefixes = {task: "- [ ] ", bullet: "- ", numbered: "1. "}

function readBody(body) {
  const blocks = []
  let rows = []
  const lines = body.split(/\r?\n/)
  for (let index = 0; index < lines.length; index++) {
    const raw = lines[index]
    if (/^\|(?:\s*:?-{3,}:?\s*\|)+\s*$/.test(raw)) continue
    if (raw.startsWith("|") && raw.endsWith("|") && raw.length > 1) {
      const cells = raw.slice(1, -1).split("|").map(cell =>
        schema.node("table_cell", null, readInline(cell.trim().replaceAll("&#124;", "|"))))
      rows.push(schema.node("table_row", null, cells))
      continue
    }
    if (rows.length) {
      blocks.push(schema.node("table", null, rows))
      rows = []
    }
    const fence = raw.match(/^(\x60{3,})[a-z\d_+.-]*\s*$/i)
    const close = fence ? lines.findIndex((line, i) => i > index && line.trim() === fence[1]) : -1
    const image = raw.match(imageMarker)
    const remoteImage = remoteImageAttrs(raw)
    const legacyCode = raw.match(/^<code>(.+)<\/code>$/)
    const markerOnly = raw.match(/^( {0,8})([-*+•]|\d+[.)])\s*$/)
    const following = lines[index + 1]
    const continuation = markerOnly && following?.trim() && !/^\s*(?:#{1,6} |[-*+•](?:\s|$)|\d+[.)](?:\s|$)|\||>|\x60{3}|\[\[)/.test(following)
    const line = continuation ? `${markerOnly[1]}${markerOnly[2]} ${following.trimStart()}` : raw
    const list = line.match(/^( {0,8})(- \[ \] |[-*+•] |\d+[.)] )(.*)$/)
    const heading = raw.match(/^(#{1,6}) (.*)$/)
    if (close > index) {
      const code = lines.slice(index + 1, close).join("\n")
      blocks.push(schema.node("code_block", null, code ? schema.text(code) : null))
      index = close
      continue
    }
    if (legacyCode && !legacyCode[1].includes("</code>")) {
      blocks.push(schema.nodes.code_block.create(null, schema.text(legacyCode[1])))
      continue
    }
    if (image) {
      blocks.push(schema.node("doc_image", {key: image[1]}))
      continue
    }
    if (remoteImage) {
      blocks.push(schema.node("doc_image", remoteImage))
      continue
    }
    if (/^(?:-{3,}|\*{3,}|_{3,})\s*$/.test(raw)) {
      blocks.push(schema.nodes.divider.create())
      continue
    }
    if (list) {
      if (continuation) index++
      const [, spaces, prefix, content] = list
      const type = prefix === "- [ ] " ? "task" : /^\d/.test(prefix) ? "numbered" : "bullet"
      blocks.push(schema.node(type, {indent: Math.floor(spaces.length / 2)}, readInline(content)))
    } else if (heading) {
      blocks.push(schema.node("heading", {level: Math.min(6, heading[1].length + 1)}, readInline(heading[2])))
    } else blocks.push(schema.node("paragraph", null, readInline(raw)))
  }
  if (rows.length) blocks.push(schema.node("table", null, rows))
  return schema.node("doc", null, blocks.length ? blocks : [schema.nodes.paragraph.create()])
}

function writeInline(block) {
  let value = ""
  block.forEach(text => {
    if (text.type === schema.nodes.hard_break) {
      value += "<br>"
      return
    }
    let part = text.type === schema.nodes.mention ? text.type.spec.leafText(text) : text.text
    for (const [name, open, close] of formats) {
      if (schema.marks[name].isInSet(text.marks)) part = open + part + close
    }
    const link = schema.marks.link.isInSet(text.marks)
    if (link) part = `<a href="${encodeURIComponent(link.attrs.href)}">${part}</a>`
    value += part
  })
  return value
}

function writeBody(doc) {
  const lines = []
  doc.forEach((block, _, index) => {
    if (block.type === schema.nodes.divider) {
      lines.push("---")
      return
    }
    if (block.type === schema.nodes.doc_image) {
      const {key, src, alt} = block.attrs
      lines.push(key ? `[[image:${key}]]` : `[[image-url:${encodeURIComponent(src)}|${encodeURIComponent(alt)}]]`)
      return
    }
    if (block.type === schema.nodes.code_block) {
      const longest = Math.max(2, ...Array.from(block.textContent.matchAll(/\x60+/g), match => match[0].length))
      const fence = String.fromCharCode(96).repeat(longest + 1)
      lines.push(fence, block.textContent, fence)
      return
    }
    if (block.type === schema.nodes.heading) {
      lines.push("#".repeat(block.attrs.level - 1) + " " + writeInline(block))
      return
    }
    if (block.type !== schema.nodes.table) {
      lines.push("  ".repeat(block.attrs.indent ?? 0) + (prefixes[block.type.name] || "") + writeInline(block))
      return
    }
    if (index && doc.child(index - 1).type === schema.nodes.table) lines.push("")
    block.forEach(row => {
      const cells = []
      row.forEach(cell => cells.push(writeInline(cell).replaceAll("|", "&#124;")))
      lines.push(`| ${cells.join(" | ")} |`)
    })
  })
  return lines.join("\n")
}

function addImageEdges(tr) {
  const {paragraph, doc_image} = schema.nodes
  if (tr.doc.firstChild?.type === doc_image) tr.insert(0, paragraph.create())
  if (tr.doc.lastChild?.type === doc_image) tr.insert(tr.doc.content.size, paragraph.create())
  return tr
}

function isEmptyDraft(doc) {
  return doc.children.every(block =>
    block.type === schema.nodes.paragraph && !block.content.size)
}

function numberedCodeView(node) {
  const dom = document.createElement("div")
  dom.className = "dl-numbered-code"
  const gutter = document.createElement("pre")
  gutter.className = "dl-code-numbers"
  gutter.setAttribute("aria-hidden", "true")
  gutter.contentEditable = "false"
  const pre = document.createElement("pre")
  pre.className = "dl-code-block"
  const contentDOM = pre.appendChild(document.createElement("code"))
  const copy = document.createElement("button")
  copy.type = "button"
  copy.className = "dl-code-copy"
  copy.dataset.copyCode = ""
  copy.contentEditable = "false"
  copy.setAttribute("aria-label", "Copy code")
  copy.title = "Copy code"
  const icon = document.createElement("span")
  icon.className = "hero-document-duplicate"
  icon.setAttribute("aria-hidden", "true")
  copy.append(icon)
  dom.append(gutter, pre, copy)

  const update = current => {
    if (current.type !== schema.nodes.code_block) return false
    const count = current.textContent.split("\n").length
    gutter.textContent = Array.from({length: count}, (_, index) => index + 1).join("\n")
    return true
  }
  update(node)
  return {
    dom, contentDOM, update,
    stopEvent: event => copy.contains(event.target),
    ignoreMutation: mutation => gutter.contains(mutation.target) || copy.contains(mutation.target)
  }
}

function blockAt(doc, index) {
  if (index < 0 || index >= doc.childCount) return null
  let pos = 0
  for (let i = 0; i < index; i++) pos += doc.child(i).nodeSize
  return {index, pos, node: doc.child(index)}
}

function moveBlock(state, index, direction) {
  const block = blockAt(state.doc, index)
  const neighbor = blockAt(state.doc, index + direction)
  if (!block || !neighbor) return null
  const start = Math.min(block.pos, neighbor.pos)
  const end = start + block.node.nodeSize + neighbor.node.nodeSize
  const nodes = direction < 0 ? [block.node, neighbor.node] : [neighbor.node, block.node]
  const tr = state.tr.replaceWith(start, end, Fragment.fromArray(nodes))
  const dest = direction < 0 ? start : start + neighbor.node.nodeSize
  return tr.setSelection(Selection.near(tr.doc.resolve(dest + 1)))
}

function deleteBlock(state, index) {
  const block = blockAt(state.doc, index)
  if (!block) return null
  const replacement = state.doc.childCount === 1 ? schema.nodes.paragraph.create() : Fragment.empty
  const tr = state.tr.replaceWith(block.pos, block.pos + block.node.nodeSize, replacement)
  return tr.setSelection(Selection.near(tr.doc.resolve(Math.min(block.pos, tr.doc.content.size))))
}

const insertOptions = [
  ["table", "▦", "Table", "Organize information in rows and columns"],
  ["code_block", "</>", "Code block", "Keep code and terminal commands on separate lines"],
  ["task", "☑", "Action item", "Add an item to a task list"],
  ["image", "▧", "Image", "Attach an image from your device"],
  ["mention", "@", "Mention", "Find someone in this workspace"],
  ["emoji-picker", "☺", "Emoji", "Add an emoji to the page"],
  ["info", "ⓘ", "Info panel", "Call attention to important information"],
  ["heading", "H", "Heading", "Start a new section"],
  ["bullet", "•", "Bulleted list", "Group related items"],
  ["numbered", "1.", "Numbered list", "Put items in order"],
  ["contents", "☷", "Table of contents", "Link to the headings on this page"]
]

function startBlockInsert(state, index) {
  const block = blockAt(state.doc, index)
  if (!block) return null

  if (!block.node.isTextblock) {
    const end = block.pos + block.node.nodeSize
    const paragraph = schema.nodes.paragraph.create(null, schema.text("/"))
    const tr = state.tr.insert(end, paragraph)
    return tr.setSelection(Selection.near(tr.doc.resolve(end + 2)))
  }

  const {$from, empty} = state.selection
  const end = block.pos + block.node.nodeSize - 1
  const pos = empty && $from.index(0) === index ? $from.pos : end
  const previous = state.doc.resolve(pos).nodeBefore?.text?.slice(-1)
  const slash = previous && !/\s/.test(previous) ? " /" : "/"
  const tr = state.tr.insertText(slash, pos)
  return tr.setSelection(Selection.near(tr.doc.resolve(pos + slash.length)))
}

export const MentionPicker = {
  mounted() {
    const form = this.el.closest("form")
    const source = form.querySelector("input[name='page[body]']")
    const title = form.querySelector("input[name='page[title]']")
    const toolbar = form.querySelector("#doc-mention-tools")
    const matches = form.querySelector("#doc-mention-matches")
    const members = toolbar.querySelector("[data-members]")
    const blocks = form.querySelector("[data-block-picker]")
    const bodyImageInput = form.querySelector("[data-body-image-input]")
    const imageStatus = form.querySelector("[data-body-image-status]")
    const savedImages = JSON.parse(this.el.dataset.inlineImages || "{}")
    const localImages = new Map()
    this.localImages = localImages
    const writing = this.el.parentElement
    const controls = writing.querySelector("#doc-block-controls")
    const blockMenu = writing.querySelector("#doc-block-menu")
    const selectionBand = writing.querySelector("#doc-block-selection")
    const plus = controls.querySelector("[data-block-action='insert']")
    const grip = controls.querySelector("[data-block-action='menu']")
    let focusedBlock = 0
    let menuBlock = null
    let showMoreElements = false
    const token = state => {
      const {$from, empty} = state.selection
      return empty && $from.parent.textBetween(0, $from.parentOffset, "", "\ufffc").match(/(?:^|[\s\ufffc])(@([^\s/{}]*)|\/([^\s@/{}]*))$/u)
    }
    const marks = {...schema.marks, bold: schema.marks.strong}
    const changeIndent = delta => (state, dispatch) => {
      const {from, to, $from} = state.selection
      const tr = state.tr
      const apply = (node, pos) => {
        if (node.attrs.indent === undefined) return
        const indent = Math.max(0, Math.min(4, node.attrs.indent + delta))
        if (indent !== node.attrs.indent) tr.setNodeMarkup(pos, null, {indent})
      }
      if (from === to && $from.depth) apply($from.parent, $from.before())
      else state.doc.nodesBetween(from, to, apply)
      if (!tr.docChanged) return false
      dispatch?.(tr)
      return true
    }
    const shortcuts = {
      "Mod-z": undo, "Mod-y": redo, "Mod-Shift-z": redo,
      "Mod-b": toggleMark(marks.bold), "Mod-i": toggleMark(marks.italic), "Mod-u": toggleMark(marks.underline),
      "Mod-Shift-s": toggleMark(marks.strike), "Mod-Shift-m": toggleMark(marks.code),
      "Mod-Shift-,": toggleMark(marks.sub), "Mod-Shift-.": toggleMark(marks.sup),
      "Mod-Shift-8": setBlockType(schema.nodes.bullet), "Mod-Shift-7": setBlockType(schema.nodes.numbered),
      "Mod-Shift-6": setBlockType(schema.nodes.task), Tab: changeIndent(1), "Shift-Tab": changeIndent(-1),
      Enter: (state, dispatch) => {
        const block = state.selection.$from.parent
        if (block.attrs.indent === undefined) return false
        if (!block.content.size) return setBlockType(schema.nodes.paragraph)(state, dispatch)
        return splitBlockAs(() => ({type: block.type, attrs: block.attrs}))(state, dispatch)
      }
    }
    let view
    const formatCodeBlocks = async () => {
      const candidates = []
      view.state.doc.forEach(node => {
        if (node.type === schema.nodes.code_block) candidates.push(node)
      })
      const results = await Promise.all(candidates.map(async node => ({
        node, text: await formatDocumentationCode(node.textContent)
      })))
      if (this.destroying) return
      const tr = view.state.tr
      const replacements = new Map(results.filter(({node, text}) => node.textContent !== text).map(result => [result.node, result.text]))
      view.state.doc.forEach((node, pos) => {
        const text = replacements.get(node)
        if (text === undefined) return
        tr.replaceWith(tr.mapping.map(pos + 1), tr.mapping.map(pos + node.nodeSize - 1),
          text ? schema.text(text) : Fragment.empty)
      })
      if (tr.docChanged) view.dispatch(tr.setMeta("addToHistory", false))
    }
    const prepareImage = (file, alt) => {
      if (!acceptsImage(file)) {
        imageStatus.textContent = "Choose a PNG, JPEG, WebP, SVG, or GIF image up to 10 MB."
        return null
      }
      const key = Array.from(crypto.getRandomValues(new Uint8Array(16)), byte => byte.toString(16).padStart(2, "0")).join("")
      const extension = file.type.split("/")[1].replace("+xml", "")
      const name = file.name && /\.(?:png|jpe?g|webp|svg|gif)$/i.test(file.name) ? file.name : `image.${extension}`
      localImages.set(key, {src: URL.createObjectURL(file), name: alt || name})
      const upload = new File([file], `devloom-inline-${key}--${name}`, {type: file.type})
      return {key, upload}
    }
    const insertImages = (files, position) => {
      imageStatus.textContent = ""
      const prepared = files.map(file => prepareImage(file)).filter(Boolean)
      if (!prepared.length) return
      const {state} = view
      let tr = state.tr
      if (position !== undefined) tr.setSelection(Selection.near(tr.doc.resolve(position)))
      const images = prepared.map(({key}) => schema.nodes.doc_image.create({key}))
      if (tr.selection.$from.depth > 1 || tr.selection.$from.parent.type.spec.code) {
        tr.insert(tr.selection.$from.after(1), images)
      } else {
        tr.replaceSelection(new Slice(Fragment.fromArray(images), 0, 0))
      }
      const finalImage = images.at(-1)
      let after
      tr.doc.forEach((node, offset) => { if (node === finalImage) after = offset + node.nodeSize })
      if (after !== undefined) {
        if (!tr.doc.nodeAt(after)?.isTextblock) tr.insert(after, schema.nodes.paragraph.create())
        tr.setSelection(TextSelection.create(tr.doc, after + 1))
      }
      view.dispatch(addImageEdges(tr).scrollIntoView())
      view.focus()
      this.upload("images", prepared.map(image => image.upload))
    }
    const blockElement = index => {
      const block = blockAt(view.state.doc, index)
      return block && view.nodeDOM(block.pos)
    }
    const placeControls = index => {
      const element = blockElement(index)
      if (!element?.getBoundingClientRect) return
      focusedBlock = index
      const rect = element.getBoundingClientRect()
      const top = rect.top - writing.getBoundingClientRect().top
      controls.style.top = `${top}px`
      blockMenu.style.top = `${top + 6}px`
      selectionBand.style.top = `${top}px`
      selectionBand.style.height = `${rect.height}px`
    }
    const closeBlockMenu = () => {
      menuBlock = null
      blockMenu.hidden = true
      selectionBand.hidden = true
      grip.setAttribute("aria-expanded", "false")
      blockMenu.querySelectorAll("details[open]").forEach(detail => { detail.open = false })
    }
    const selectBlock = (index, end = false) => {
      const block = blockAt(view.state.doc, index)
      if (!block) return
      const pos = end ? block.pos + block.node.nodeSize - 1 : block.pos + 1
      view.dispatch(view.state.tr.setSelection(Selection.near(view.state.doc.resolve(pos), end ? -1 : 1)))
    }
    const updateFormatting = state => {
      const {from, to, empty, $from} = state.selection
      toolbar.querySelectorAll("[data-command]").forEach(button => {
        const mark = marks[button.dataset.command]
        if (!mark) return
        const active = empty ? mark.isInSet(state.storedMarks || $from.marks()) : state.doc.rangeHasMark(from, to, mark)
        button.setAttribute("aria-pressed", String(Boolean(active)))
      })
    }
    const insert = (content, marker, asBlock = false) => {
      const {state} = view
      const match = token(state)
      const start = state.selection.from - (match?.[1]?.[0] === marker ? match[1].length : 0)
      let tr = state.tr.delete(start, state.selection.to)
      if (asBlock) tr = tr.replaceSelection(new Slice(readBody(content).content, 0, 0))
      else if (content) tr = tr.insertText(content)
      view.dispatch(tr.scrollIntoView())
      view.focus()
    }
    const insertTable = (rows, columns) => {
      const {state} = view
      const row = `| ${Array(columns).fill("").join(" | ")} |`
      const table = readBody(Array(rows).fill(row).join("\n")).firstChild
      const {$from} = state.selection
      const tr = $from.depth > 1
        ? state.tr.insert($from.after(1), table)
        : state.tr.replaceSelectionWith(table, false)
      const tableStart = tr.mapping.map(state.selection.from, -1)
      let tablePosition
      tr.doc.descendants((node, pos) => {
        if (node === table) tablePosition = pos
        return tablePosition === undefined
      })
      if (tablePosition !== undefined) {
        const end = tablePosition + table.nodeSize
        if (end === tr.doc.content.size) tr.insert(end, schema.nodes.paragraph.create())
      }
      tr.setSelection(Selection.near(tr.doc.resolve(tablePosition === undefined ? tableStart : tablePosition + 3)))
      view.dispatch(tr.scrollIntoView())
      view.focus()
    }
    const command = name => {
      const activeToken = token(view.state)?.[1]?.[0]
      if (activeToken === "/" && name !== "elements") insert("", "/")
      const blockType = schema.nodes[name]
      if (blockType?.isTextblock) setBlockType(blockType)(view.state, view.dispatch)
      if (marks[name]) toggleMark(marks[name])(view.state, view.dispatch)
      if (name === "clear-format") {
        const {state} = view
        view.dispatch(state.tr.removeMark(state.selection.from, state.selection.to).setStoredMarks([]))
      }
      if (name === "undo") undo(view.state, view.dispatch)
      if (name === "redo") redo(view.state, view.dispatch)
      if (name === "indent" || name === "outdent") changeIndent(name === "indent" ? 1 : -1)(view.state, view.dispatch)
      if (name === "elements") {
        if (activeToken === "/") {
          view.focus()
          return suggest(view.state)
        }
        const previous = view.state.selection.$from.nodeBefore?.text?.slice(-1)
        return insert(previous && !/\s/.test(previous) ? " /" : "/")
      }
      if (name === "emoji-picker") {
        const picker = toolbar.querySelector(".dl-emoji-options").closest("details")
        picker.open = true
        picker.querySelector("button").focus()
        return
      }
      if (name === "table") return insertTable(2, 2)
      if (name === "preview") {
        const preview = form.querySelector(".dl-draft-preview")
        preview.open = true
        preview.querySelector("summary").focus()
        preview.scrollIntoView({block: "nearest"})
        return
      }
      if (name === "info") return insert("> Add your information here", "/", true)
      if (name === "contents") return insert("[[Table of contents]]", "/", true)
      if (name === "image") return bodyImageInput.click()
      if (name === "header-image") return form.querySelector(".dl-title-tools input[type=file]").click()
      if (name === "mention") {
        const {$from} = view.state.selection
        const previous = $from.nodeBefore?.text?.slice(-1)
        return insert(previous && !/\s/.test(previous) ? " @" : "@")
      }
      view.focus()
    }
    const addMember = email => {
      const {state} = view
      const match = token(state)
      const start = state.selection.from - (match?.[1]?.[0] === "@" ? match[1].length : 0)
      const tr = state.tr.replaceWith(start, state.selection.to, [
        schema.nodes.mention.create({email}), schema.text(" ")
      ])
      view.dispatch(tr.scrollIntoView())
      view.focus()
    }
    const hideSuggestions = () => {
      matches.replaceChildren()
      matches.hidden = true
      plus.setAttribute("aria-expanded", "false")
      delete matches.dataset.mode
    }
    const suggest = state => {
      hideSuggestions()
      const match = token(state)
      if (!match) return
      const isMention = match[1][0] === "@"
      const query = (match[2] ?? match[3]).toLowerCase()
      const ownEmail = members.dataset.currentEmail
      const options = Array.from(members.options).filter(o => o.value)
      const ownOption = options.find(o => o.value === ownEmail)
      const people = ownOption ? [ownOption, ...options.filter(o => o !== ownOption)] : options
      const list = isMention
        ? people.map(o => ({label: o.dataset.name, detail: o.value, run: () => addMember(o.value)}))
        : [
            ...insertOptions.map(([name, icon, label, detail]) => ({label, detail, icon, name, run: () => command(name)})),
            ...Array.from(blocks.options).filter(o => o.value).map(o => ({
              label: o.text, detail: "Workspace block template", icon: "▤", run: () => insert(o.dataset.content, "/", true)
            }))
          ]
      const results = list.filter(({label, name, detail}) =>
        label.toLowerCase().includes(query) || name?.includes(query) || (isMention && detail.toLowerCase().includes(query)))
      const fullList = !isMention && (showMoreElements || Boolean(query))
      const items = isMention ? matches : document.createElement("div")
      if (!isMention) {
        items.className = "dl-element-results"
        matches.append(items)
      }
      for (const {label, run, detail, icon} of fullList ? results : results.slice(0, isMention ? 8 : 7)) {
        const button = document.createElement("button")
        button.type = "button"
        const name = document.createElement("span")
        name.textContent = label
        button.append(name)
        button.classList.add(isMention ? "dl-person-option" : "dl-element-option")
        if (isMention) {
          const avatar = document.createElement("span")
          avatar.className = "dl-mention-avatar"
          avatar.setAttribute("aria-hidden", "true")
          avatar.textContent = label.trim().split(/\s+/).slice(0, 2).map(word => Array.from(word)[0]).join("")
          button.prepend(avatar)
        } else {
          const symbol = document.createElement("span")
          symbol.className = "dl-element-icon"
          symbol.setAttribute("aria-hidden", "true")
          symbol.textContent = icon
          button.prepend(symbol)
        }
        const caption = document.createElement("small")
        caption.textContent = detail
        button.append(caption)
        button.addEventListener("click", run)
        items.append(button)
      }
      if (isMention) {
        const heading = document.createElement("div")
        heading.className = "dl-mention-heading"
        heading.textContent = matches.childElementCount ? "People" : "No workspace members found"
        matches.firstElementChild?.classList.add("is-first")
        matches.prepend(heading)
        const directory = document.createElement("a")
        directory.href = members.dataset.membersUrl
        directory.className = "dl-mention-directory"
        directory.textContent = "+  Workspace members"
        matches.append(directory)
      } else if (!results.length) {
        items.textContent = "No matching elements"
      } else if (!fullList && results.length > 7) {
        const more = document.createElement("button")
        more.type = "button"
        more.className = "dl-element-more"
        more.textContent = "⋯  View more"
        more.addEventListener("click", () => {
          showMoreElements = true
          suggest(view.state)
          matches.querySelectorAll(".dl-element-option")[7]?.focus()
        })
        matches.append(more)
      }
      if (!isMention) {
        matches.dataset.mode = "elements"
        items.firstElementChild?.classList.add("is-first")
        plus.setAttribute("aria-expanded", "true")
      }
      if (!matches.childElementCount) return
      const caret = view.coordsAtPos(state.selection.from - match[1].length)
      const area = matches.parentElement.getBoundingClientRect()
      const width = Math.min(area.width, 360)
      matches.style.left = `${Math.max(0, Math.min(area.width - width, caret.left - area.left))}px`
      matches.style.top = `${caret.bottom - area.top + 6}px`
      matches.hidden = false
      if (!isMention) {
        const room = window.innerHeight - caret.bottom - 62
        items.style.maxHeight = `clamp(140px, ${room}px, 470px)`
      }
      if (isMention && matches.getBoundingClientRect().bottom > window.innerHeight - 12 && caret.top > matches.offsetHeight + 12) {
        matches.style.top = `${caret.top - area.top - matches.offsetHeight - 6}px`
      }
    }
    const pasteDocument = (editor, event) => {
      const clipboard = event.clipboardData
      if (!clipboard) return false

      const plain = clipboard.getData("text/plain")
      const html = event.shiftKey ? "" : clipboard.getData("text/html")
      const files = Array.from(clipboard.files)
      if (!files.length) {
        for (const item of clipboard.items) {
          const file = item.kind === "file" && item.getAsFile()
          if (file) files.push(file)
        }
      }
      const imageFiles = files.filter(file => file.type.startsWith("image/"))
      if (editor.state.selection.$from.parent.type.spec.code && plain) return false

      event.preventDefault()
      imageStatus.textContent = ""
      const prepared = []
      const stage = (file, alt) => {
        const image = prepareImage(file, alt)
        if (image) prepared.push(image)
        return image?.key
      }

      let content = Fragment.empty
      if (html) {
        try {
          const template = document.createElement("template")
          template.innerHTML = normalizeDocumentationHTML(html, stage,
            key => localImages.has(key) || Boolean(savedImages[key]),
            () => {
              imageStatus.textContent = "Some images weren’t on the clipboard. Upload them separately or copy the image itself."
            }, () => imageFiles.shift())
          const markdown = /^(?:#{1,6} |[\x60]{3,}|[ \t]*\d+\. |[ \t]*[-*] )/m
          const formatted = template.content.querySelector("h1,h2,h3,h4,h5,h6,a,pre,table,figure,.dl-numbered,.dl-bullet")
          if (formatted || !markdown.test(plain)) {
            content = ProseMirrorDOMParser.fromSchema(schema).parse(template.content).content
          }
        } catch {
          imageStatus.textContent = "Rich formatting could not be read. Pasted the available text instead."
        }
      }
      if (plain && (!content.size || (content.childCount === 1 &&
          content.firstChild.type === schema.nodes.paragraph && !content.firstChild.content.size))) {
        content = readBody(plain).content
      }

      const images = imageFiles.map(file => stage(file)).filter(Boolean)
        .map(key => schema.nodes.doc_image.create({key}))
      if (images.length) {
        if (!plain && content.childCount === 1 && !content.firstChild.content.size &&
            content.firstChild.type === schema.nodes.paragraph) content = Fragment.empty
        content = content.append(Fragment.fromArray(images))
      }
      if (!content.size || (!plain && !images.length && content.childCount === 1 &&
          content.firstChild.type === schema.nodes.paragraph && !content.firstChild.content.size)) {
        if (!imageStatus.textContent) imageStatus.textContent = "No text or supported images were available to paste."
        return true
      }

      const {state} = editor
      const firstBlock = content.firstChild
      const firstLine = firstBlock.textContent.trim()
      const isDocument = content.childCount > 1 && firstBlock.type === schema.nodes.paragraph
      if (title && !title.value.trim() && isEmptyDraft(state.doc) && firstLine &&
          (firstBlock.type === schema.nodes.heading || (isDocument && firstLine.length <= 160))) {
        title.value = Array.from(firstLine).slice(0, 160).join("")
      }
      const {$from} = state.selection
      const singleParagraph = content.childCount === 1 && content.firstChild.type === schema.nodes.paragraph
      const open = singleParagraph ? 1 : 0
      const tr = state.tr
      if (!singleParagraph && ($from.depth > 1 || $from.parent.type.spec.code)) {
        tr.insert($from.after(1), content)
      } else {
        tr.replaceSelection(new Slice(content, open, open))
      }
      if (!tr.docChanged) return true

      const insertedKeys = new Set()
      tr.doc.descendants(node => {
        if (node.type === schema.nodes.doc_image) insertedKeys.add(node.attrs.key)
      })
      editor.dispatch(addImageEdges(tr).setMeta("paste", true).setMeta("uiEvent", "paste").scrollIntoView())
      const uploads = prepared.filter(image => insertedKeys.has(image.key)).map(image => image.upload)
      if (uploads.length) this.upload("images", uploads)

      clearTimeout(this.formatTimer)
      this.formatTimer = setTimeout(formatCodeBlocks, 0)
      return true
    }
    const editorState = EditorState.create({schema, doc: readBody(source.value), plugins: [history(), keymap(shortcuts), keymap(baseKeymap)]})
    view = new EditorView(this.el, {
      state: editorState.apply(addImageEdges(editorState.tr).setMeta("addToHistory", false)),
      attributes: {role: "textbox", "aria-label": "Content", "aria-multiline": "true"},
      nodeViews: {
        code_block: numberedCodeView,
        doc_image(node) {
          const dom = document.createElement("figure")
          dom.className = "dl-inline-image"
          const {key, src, alt} = node.attrs
          if (key) dom.dataset.docInlineKey = key
          const image = src ? {src, name: alt} : localImages.get(key) || savedImages[key]
          if (image) {
            const img = document.createElement("img")
            img.src = image.src
            img.alt = image.name
            img.draggable = false
            img.referrerPolicy = "no-referrer"
            img.loading = "lazy"
            dom.append(img)
          } else {
            dom.textContent = "Image unavailable"
          }
          return {dom}
        },
        mention(node) {
          const dom = document.createElement("span")
          const {email} = node.attrs
          const member = Array.from(members.options).find(o => o.value === email)
          dom.className = "dl-mention"
          dom.dataset.mentionEmail = email
          dom.textContent = `@${member?.dataset.name || email}`
          dom.title = email
          return {dom}
        }
      },
      handleDOMEvents: {
        paste: pasteDocument
      },
      handleDrop: (_view, event, _slice, moved) => {
        if (moved || !event.dataTransfer?.files.length) return false
        event.stopPropagation()
        const files = Array.from(event.dataTransfer.files)
        const position = view.posAtCoords({left: event.clientX, top: event.clientY})?.pos
        insertImages(files, position)
        return true
      },
      handleKeyDown: (_view, event) => {
        const {selection} = view.state
        if (selection instanceof NodeSelection && selection.node.type === schema.nodes.doc_image &&
            ["ArrowUp", "ArrowDown", "Enter"].includes(event.key)) {
          const before = event.key === "ArrowUp" || (event.key === "Enter" && event.shiftKey)
          const pos = before ? selection.from : selection.to
          const adjacent = view.state.doc.resolve(pos)[before ? "nodeBefore" : "nodeAfter"]
          const tr = view.state.tr
          if (!adjacent?.isTextblock || event.key === "Enter") tr.insert(pos, schema.nodes.paragraph.create())
          const inside = before && !tr.docChanged ? pos - 1 : pos + 1
          view.dispatch(tr.setSelection(TextSelection.create(tr.doc, inside)).scrollIntoView())
          return true
        }
        if (event.key === "Escape") hideSuggestions()
        const first = matches.querySelector("button")
        if (event.key === "Enter" && first) {
          first.click()
          return true
        }
        if (event.key === "ArrowDown" && first) {
          first.focus()
          return true
        }
        return false
      },
      dispatchTransaction: tr => {
        const next = view.state.apply(tr)
        view.updateState(next)
        if (tr.docChanged) {
          closeBlockMenu()
          source.value = writeBody(next.doc)
          source.dispatchEvent(new Event("input", {bubbles: true}))
        }
        if (menuBlock === null) placeControls(next.selection.$from.index(0))
        suggest(next)
        updateFormatting(next)
      }
    })
    this.view = view
    formatCodeBlocks()
    this.listeners = new AbortController()
    const options = {signal: this.listeners.signal}
    form.addEventListener("submit", () => {
      source.value = writeBody(view.state.doc)
    }, {...options, capture: true})
    document.addEventListener("paste", event => {
      if (event.defaultPrevented || !isEmptyDraft(view.state.doc) || !event.clipboardData) return
      const target = event.target
      const pageHasFocus = target === document.body || target === document.documentElement ||
        (form.contains(target) && !target.closest("input,textarea,select,button,a,[contenteditable]"))
      const titleHasDocument = target === title && !title.value.trim() &&
        /\S[^\r\n]*\r?\n\s*\S/.test(event.clipboardData.getData("text/plain"))
      if ((pageHasFocus || titleHasDocument) && pasteDocument(view, event)) view.focus()
    }, options)
    bodyImageInput.addEventListener("change", () => {
      if (bodyImageInput.files.length) insertImages(Array.from(bodyImageInput.files))
      bodyImageInput.value = ""
    }, options)
    bindDocumentationAppearance(form, options)
    updateFormatting(view.state)
    placeControls(0)
    writing.addEventListener("pointermove", event => {
      if (!blockMenu.hidden || !matches.hidden || controls.contains(event.target)) return
      const children = Array.from(view.dom.children)
      const block = children.findIndex(element => {
        const rect = element.getBoundingClientRect()
        return event.clientY >= rect.top && event.clientY <= rect.bottom
      })
      if (block >= 0) placeControls(block)
    }, options)
    controls.addEventListener("focusin", () => placeControls(focusedBlock), options)
    writing.addEventListener("keydown", event => {
      if (event.key === "Escape" && !blockMenu.hidden) {
        event.preventDefault()
        closeBlockMenu()
        grip.focus()
      }
    }, options)
    const openBlockMenu = () => {
      if (!blockMenu.hidden) return closeBlockMenu()
      const block = blockAt(view.state.doc, focusedBlock)
      if (!block) return
      hideSuggestions()
      menuBlock = block.index
      placeControls(block.index)
      blockMenu.querySelector("[data-block-action='move-up']").disabled = block.index === 0
      blockMenu.querySelector("[data-block-action='move-down']").disabled = block.index === view.state.doc.childCount - 1
      const copy = blockMenu.querySelector("[data-block-action='copy']")
      copy.disabled = !form.querySelector("[data-copy-link]:enabled") || !block.node.textContent.trim()
      const format = blockMenu.querySelector("summary")
      format.parentElement.hidden = !block.node.isTextblock
      const templates = blockMenu.querySelector("[data-block-templates]")
      templates.replaceChildren()
      for (const option of Array.from(blocks.options).filter(option => option.value)) {
        const button = document.createElement("button")
        button.type = "button"
        button.dataset.blockTemplate = option.dataset.content
        button.textContent = option.text
        templates.append(button)
      }
      templates.parentElement.hidden = !templates.childElementCount
      blockMenu.hidden = false
      grip.setAttribute("aria-expanded", "true")
      selectionBand.hidden = false
      const area = writing.getBoundingClientRect()
      const top = blockMenu.getBoundingClientRect().top
      if (top + blockMenu.offsetHeight > window.innerHeight - 12 && top > blockMenu.offsetHeight + 12) {
        blockMenu.style.top = `${top - area.top - blockMenu.offsetHeight - 12}px`
      }
      blockMenu.querySelector("details:not([hidden]) > summary, button:not([disabled])[data-block-action]").focus()
    }
    const menus = Array.from(form.querySelectorAll(".dl-toolbar-menu"))
    const closeMenus = target => {
      for (const menu of menus) {
        if (!menu.contains(target)) menu.open = false
      }
    }
    const closeOutside = target => {
      closeMenus(target)
      if (!blockMenu.contains(target) && !grip.contains(target)) closeBlockMenu()
      if (!writing.contains(target) && !target.closest("[data-command='elements']")) hideSuggestions()
    }
    document.addEventListener("pointerdown", event => closeOutside(event.target), options)
    document.addEventListener("focusin", event => closeOutside(event.target), options)
    form.addEventListener("keydown", event => {
      if (event.key !== "Escape") return
      const menu = event.target.closest(".dl-toolbar-menu[open]")
      if (menu) {
        menu.open = false
        menu.querySelector("summary").focus()
      }
    }, options)
    const tableGrid = toolbar.querySelector(".dl-table-grid")
    const tableCells = Array.from(tableGrid.querySelectorAll("button"))
    const tableSize = toolbar.querySelector("[data-table-size]")
    const highlightTable = cell => {
      if (!cell?.matches("[data-table-row]")) return
      const row = Number(cell.dataset.tableRow)
      const col = Number(cell.dataset.tableCol)
      tableSize.textContent = `${col} × ${row}`
      for (const candidate of tableCells) {
        candidate.classList.toggle("is-selected", Number(candidate.dataset.tableRow) <= row && Number(candidate.dataset.tableCol) <= col)
        candidate.tabIndex = candidate === cell ? 0 : -1
      }
    }
    tableGrid.addEventListener("pointerover", event => highlightTable(event.target), options)
    tableGrid.addEventListener("focusin", event => highlightTable(event.target), options)
    tableGrid.addEventListener("keydown", event => {
      const offset = {ArrowLeft: [0, -1], ArrowRight: [0, 1], ArrowUp: [-1, 0], ArrowDown: [1, 0]}[event.key]
      if (!offset) return
      event.preventDefault()
      const row = Number(event.target.dataset.tableRow) + offset[0]
      const col = Number(event.target.dataset.tableCol) + offset[1]
      tableGrid.querySelector(`[data-table-row="${row}"][data-table-col="${col}"]`)?.focus()
    }, options)
    highlightTable(tableCells[0])
    matches.addEventListener("keydown", event => {
      if (event.key === "Escape") {
        hideSuggestions()
        view.focus()
      }
      if (event.key === "ArrowDown" || event.key === "ArrowUp") {
        event.preventDefault()
        const choices = Array.from(matches.querySelectorAll("button,a"))
        const next = choices.indexOf(event.target) + (event.key === "ArrowDown" ? 1 : -1)
        choices[next]?.focus()
      }
    }, options)
    form.addEventListener("focusout", event => {
      if (event.relatedTarget && !matches.parentElement.contains(event.relatedTarget)) hideSuggestions()
    }, options)
    matches.addEventListener("mousedown", event => { if (event.target.closest("button")) event.preventDefault() }, options)
    form.addEventListener("mousedown", e => { if (e.target.closest("[data-command],button[data-content],[data-table-row],[data-emoji],[data-block-action='insert']")) e.preventDefault() }, options)
    form.addEventListener("click", async e => {
      const button = e.target.closest("button")
      const action = button?.dataset.blockAction
      if (action === "insert") {
        const index = focusedBlock
        closeBlockMenu()
        showMoreElements = false
        const {state} = view
        const alreadyAtSlash = state.selection.$from.index(0) === index && token(state)?.[1]?.[0] === "/"
        if (!alreadyAtSlash) {
          const tr = startBlockInsert(state, index)
          if (!tr) return
          view.dispatch(tr.scrollIntoView())
        }
        view.focus()
        suggest(view.state)
        return
      }
      if (action === "menu") return openBlockMenu()
      if (button && blockMenu.contains(button) && menuBlock !== null) {
        const index = menuBlock
        const block = blockAt(view.state.doc, index)
        closeBlockMenu()
        if (!block) return
        if (action === "copy") {
          const text = blockElement(index)?.textContent?.trim().replace(/\s+/g, " ").slice(0, 120)
          if (text) {
            const url = new URL(location.href)
            url.hash = `:~:text=${encodeURIComponent(text).replaceAll("-", "%2D")}`
            try { await navigator.clipboard.writeText(url.href) }
            catch { window.prompt("Copy link to block", url.href) }
          }
        } else if (action === "delete" || action?.startsWith("move-")) {
          const tr = action === "delete" ? deleteBlock(view.state, index)
            : moveBlock(view.state, index, action === "move-up" ? -1 : 1)
          if (tr) view.dispatch(tr.scrollIntoView())
        } else if (button.dataset.blockFormat) {
          selectBlock(index)
          setBlockType(schema.nodes[button.dataset.blockFormat])(view.state, view.dispatch)
        } else if (button.dataset.blockTemplate) {
          const end = block.pos + block.node.nodeSize
          const start = block.node.isTextblock && !block.node.content.size ? block.pos : end
          const content = readBody(button.dataset.blockTemplate).content
          const tr = view.state.tr.replaceWith(start, end, content)
          tr.setSelection(Selection.near(tr.doc.resolve(start + 1)))
          view.dispatch(tr.scrollIntoView())
        }
        view.focus()
        return
      }
      const menu = button?.closest(".dl-toolbar-menu")
      if (menu && (!menu.classList.contains("dl-appearance-menu") || button.dataset.command)) menu.open = false
      if (button?.dataset.tableRow) insertTable(Number(button.dataset.tableRow), Number(button.dataset.tableCol))
      if (button?.dataset.emoji) insert(button.dataset.emoji)
      if (button?.dataset.command) {
        if (button.dataset.command === "elements") showMoreElements = false
        command(button.dataset.command)
      }
      if (button?.dataset.content) insert(button.dataset.content, null, true)
      if (button?.matches("[data-copy-link]")) {
        try {
          await navigator.clipboard.writeText(location.href)
          const status = form.querySelector("[data-copy-status]")
          status.textContent = "Page link copied"
          status.classList.add("dl-copy-feedback")
          clearTimeout(this.copyFeedback)
          this.copyFeedback = setTimeout(() => status.classList.remove("dl-copy-feedback"), 2200)
        } catch (error) {
          if (error.name !== "AbortError") window.prompt("Copy page link", location.href)
        }
      }
    }, options)
    const listen = form.querySelector("[data-listen]")
    if ("speechSynthesis" in window && "SpeechSynthesisUtterance" in window) {
      const status = form.querySelector("[data-listen-status]")
      const reset = () => {
        this.speaking = false
        listen.setAttribute("aria-pressed", "false")
        listen.querySelector("span:last-child").textContent = "Listen"
      }
      listen.hidden = false
      listen.addEventListener("click", () => {
        if (this.speaking) {
          speechSynthesis.cancel()
          reset()
          return
        }
        const title = form.querySelector("[name='page[title]']").value
        const text = [title, view.dom.innerText].filter(value => value.trim()).join(". ")
        if (!text) {
          status.textContent = "Add text to listen to the draft."
          return
        }
        status.textContent = ""
        const utterance = new SpeechSynthesisUtterance(text)
        utterance.lang = document.documentElement.lang || "en"
        utterance.onend = reset
        utterance.onerror = reset
        this.speaking = true
        listen.setAttribute("aria-pressed", "true")
        listen.querySelector("span:last-child").textContent = "Stop"
        speechSynthesis.speak(utterance)
      }, options)
    }
    form.addEventListener("change", e => {
      if (!e.target.matches("select")) return
      if (e.target.matches("[data-style]")) return command(e.target.value)
      if (e.target.matches("[data-block-picker],[data-template-picker]") && e.target.value) {
        insert(e.target.selectedOptions[0].dataset.content, null, true)
        e.target.value = ""
      }
    }, options)
  },
  destroyed() {
    this.destroying = true
    clearTimeout(this.formatTimer)
    if (this.speaking) speechSynthesis.cancel()
    clearTimeout(this.copyFeedback)
    this.listeners.abort()
    this.view.destroy()
    for (const {src} of this.localImages.values()) URL.revokeObjectURL(src)
  }
}
