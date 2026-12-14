const supportedImage = /^(?:image\/png|image\/jpeg|image\/webp|image\/gif|image\/svg\+xml)$/i
export const maxImageSize = 10_000_000

export function acceptsImage(file) {
  return supportedImage.test(file.type) && file.size <= maxImageSize
}

export function publicImageURL(value) {
  return documentURL(value, ["https:"])
}

export function documentationLink(value) {
  return /^#[\p{L}\p{N}_-]{1,200}$/u.test(value || "") ? value : documentURL(value)
}

export function documentURL(value, protocols = ["http:", "https:"]) {
  if (!value || value.length > 2048) return null
  try {
    const url = new URL(value)
    return protocols.includes(url.protocol) && !url.username && !url.password && url.href.length <= 2048
      ? url.href : null
  } catch {
    return null
  }
}

function embeddedImage(element) {
  const src = element.getAttribute("src") || ""
  const match = src.match(/^data:(image\/(?:png|jpeg|webp|gif|svg\+xml));base64,([a-z0-9+/=]+)$/i)
  if (!match || match[2].length > Math.ceil(maxImageSize / 3) * 4) return null
  try {
    const bytes = Uint8Array.from(atob(match[2]), char => char.charCodeAt(0))
    const extension = match[1].split("/")[1].replace("+xml", "")
    return new File([bytes], `pasted-image.${extension}`, {type: match[1].toLowerCase()})
  } catch {
    return null
  }
}

const imageFigures = "figure[data-doc-inline-key],figure[data-doc-remote-src]"
const blockWrappers = "div,p,section,article,blockquote"

function readCode(node) {
  let value = ""
  for (const child of node.childNodes) {
    if (child.nodeType === 3) value += child.nodeValue
    else if (child.nodeType === 1) {
      if (child.tagName === "BR") value += "\n"
      else if (child.matches(`${blockWrappers},[data-line],span.line`)) {
        if (value && !value.endsWith("\n")) value += "\n"
        value += readCode(child)
        if (child.nextSibling && !value.endsWith("\n")) value += "\n"
      } else value += readCode(child)
    }
  }
  return value
}

function cleanCodeBlock(source) {
  const pre = document.createElement("pre")
  const code = document.createElement("code")
  code.textContent = readCode(source)
  pre.append(code)
  return pre
}

function imageSource(image) {
  for (const attribute of ["data-src", "src"]) {
    const src = publicImageURL(image.getAttribute(attribute))
    if (src) return src
  }
  for (const element of [image, ...Array.from(image.closest("picture")?.querySelectorAll("source") || [])]) {
    const srcset = element.getAttribute("srcset") || element.getAttribute("data-srcset") || ""
    for (const candidate of srcset.split(",")) {
      const src = publicImageURL(candidate.trim().split(/\s+/)[0])
      if (src) return src
    }
  }
  return null
}

export function normalizeDocumentationHTML(html, prepareImage, knownImage, missingImage, takeClipboardImage) {
  const template = document.createElement("template")
  template.innerHTML = html
  const root = template.content
  root.querySelectorAll("script, style, template, iframe, button, [hidden], [aria-hidden=true]").forEach(node => node.remove())

  const headings = Array.from(root.querySelectorAll("h1,h2,h3,h4,h5,h6"))
  const headingLinks = new Map(headings.filter(node => node.id).map(node => [
    node.id, node.textContent.toLowerCase().replace(/[^\p{L}\p{N}]+/gu, "-").replace(/^-|-$/g, "")
  ]))
  for (const anchor of root.querySelectorAll('a[href^="#"]')) {
    const fragment = anchor.getAttribute("href").slice(1)
    if (headingLinks.has(fragment)) anchor.setAttribute("href", "#" + headingLinks.get(fragment))
  }
  if (headings.some(heading => heading.tagName === "H1")) {
    for (const heading of headings) {
      const level = Math.min(Number(heading.tagName[1]) + 1, 6)
      const shifted = document.createElement("h" + level)
      shifted.append(...heading.childNodes)
      heading.replaceWith(shifted)
    }
  }

  const flattenList = (list, depth = 0) => {
    const rows = document.createDocumentFragment()
    const type = list.tagName === "OL" ? "numbered" : "bullet"
    for (const item of list.children) {
      if (item.tagName !== "LI") continue
      let row
      const append = child => {
        if (child.nodeType === 1 && child.matches("ul,ol")) {
          rows.append(flattenList(child, depth + 1))
          row = null
        } else if (child.nodeType === 1 && child.matches(`pre,${imageFigures}`)) {
          rows.append(child.cloneNode(true))
          row = null
        } else if (child.nodeType === 1 && child.matches(blockWrappers)) {
          if (row && child.textContent.trim()) row.append(" ")
          child.childNodes.forEach(append)
        } else if (row || child.nodeType !== 3 || child.textContent.trim()) {
          if (child.nodeType === 1 && child.tagName === "BR" && !row) return
          if (!row) {
            row = document.createElement("div")
            row.className = `dl-${type}`
            row.dataset.listIndent = Math.min(depth, 4)
            rows.append(row)
          }
          row.append(child.cloneNode(true))
        }
      }
      item.childNodes.forEach(append)
    }
    return rows
  }

  for (const pre of root.querySelectorAll("pre")) pre.replaceWith(cleanCodeBlock(pre.querySelector("code") || pre))
  for (const paragraph of root.querySelectorAll("p")) {
    const code = paragraph.querySelector("code")
    if (code && paragraph.textContent.trim() === code.textContent.trim() && code.textContent.trim()) {
      paragraph.replaceWith(cleanCodeBlock(code))
    }
  }

  for (const image of root.querySelectorAll("img")) {
    if (image.closest("figure[data-doc-inline-key]")) continue
    const embedded = embeddedImage(image)
    const src = !embedded && imageSource(image)
    const file = embedded || (!src && takeClipboardImage())
    const key = file && prepareImage(file, image.alt)
    if (key || src) {
      const figure = document.createElement("figure")
      if (key) figure.dataset.docInlineKey = key
      else {
        figure.dataset.docRemoteSrc = src
        figure.dataset.docAlt = image.alt.slice(0, 200)
      }
      const media = image.closest("picture") || image
      media.replaceWith(figure)
    } else {
      missingImage()
      image.replaceWith(image.getAttribute("alt") || "")
    }
  }
  for (const figure of root.querySelectorAll("figure[data-doc-inline-key]")) {
    if (!knownImage(figure.dataset.docInlineKey)) {
      missingImage()
      figure.remove()
    }
  }

  for (const list of root.querySelectorAll("ul,ol")) {
    if (!list.parentElement?.closest("ul,ol") && root.contains(list)) list.replaceWith(flattenList(list))
  }

  for (const paragraph of root.querySelectorAll("p")) {
    const separators = paragraph.querySelectorAll(imageFigures)
    if (!separators.length) continue
    const range = document.createRange()
    const blocks = document.createDocumentFragment()
    range.setStart(paragraph, 0)
    const appendText = () => {
      const fragment = range.cloneContents()
      if (!fragment.textContent.trim()) return
      const line = paragraph.cloneNode(false)
      line.append(fragment)
      blocks.append(line)
    }
    for (const separator of separators) {
      range.setEndBefore(separator)
      appendText()
      if (separator.tagName === "FIGURE") blocks.append(separator.cloneNode(true))
      range.setStartAfter(separator)
    }
    range.setEnd(paragraph, paragraph.childNodes.length)
    appendText()
    if (blocks.childElementCount) paragraph.replaceWith(blocks)
  }

  for (const svg of root.querySelectorAll("svg")) {
    if (!svg.matches("[role=img], [aria-label], .recharts-surface") && !svg.querySelector("title")) continue
    const alt = svg.getAttribute("aria-label") || svg.querySelector("title")?.textContent || "Chart"
    const file = new File([new XMLSerializer().serializeToString(svg)], "chart.svg", {type: "image/svg+xml"})
    const key = prepareImage(file, alt)
    if (key) {
      const figure = document.createElement("figure")
      figure.dataset.docInlineKey = key
      svg.replaceWith(figure)
    } else {
      svg.replaceWith(alt)
    }
  }

  return template.innerHTML
}
