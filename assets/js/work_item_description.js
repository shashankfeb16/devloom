import {
  Bold, ClassicEditor, Essentials, FontFamily, FontSize, Italic, Paragraph, Strikethrough, Underline,
} from "ckeditor5"

const fontFamilies = [
  "default",
  "Arial, Helvetica, sans-serif",
  "Georgia, serif",
  "'Courier New', Courier, monospace",
]

function readParagraphs(editor) {
  const root = editor.model.document.getRoot()

  return Array.from(root.getChildren(), paragraph =>
    Array.from(paragraph.getChildren(), node =>
      [node.is("element", "softBreak") ? "\n" : node.data, Object.fromEntries(node.getAttributes())],
    ),
  )
}

function plainText(paragraphs) {
  return paragraphs.map(paragraph => paragraph.map(([text]) => text).join("")).join("\n")
}

function loadDescription(editor, textarea, formatting) {
  const saved = formatting.value ? JSON.parse(formatting.value) : null
  const paragraphs = saved && plainText(saved) === textarea.value
    ? saved
    : textarea.value.split("\n").map(line => [[line, {}]])

  editor.model.enqueueChange({isUndoable: false}, writer => {
    const root = editor.model.document.getRoot()
    writer.remove(writer.createRangeIn(root))

    for (const runs of paragraphs) {
      const paragraph = writer.createElement("paragraph")
      writer.append(paragraph, root)

      for (const [text, attributes] of runs) {
        for (const [index, line] of text.split("\n").entries()) {
          if (index > 0) writer.appendElement("softBreak", attributes, paragraph)
          if (line) writer.appendText(line, attributes, paragraph)
        }
      }
    }
  })
}

export const WorkItemDescription = {
  async mounted() {
    const textarea = this.el.querySelector("textarea")
    const formatting = this.el.querySelector("[data-description-formatting]")

    try {
      const editor = await ClassicEditor.create({
        attachTo: this.el.querySelector("[data-description-source]"),
        licenseKey: this.el.dataset.licenseKey,
        plugins: [Essentials, Paragraph, Bold, Italic, Underline, Strikethrough, FontFamily, FontSize],
        root: {label: "Description", placeholder: textarea.placeholder},
        toolbar: [
          "fontFamily", "fontSize", "|", "bold", "italic", "underline", "strikethrough", "|", "undo", "redo",
        ],
        fontFamily: {options: fontFamilies},
        fontSize: {options: ["tiny", "small", "default", "big", "huge"]},
      })

      if (!this.el.isConnected) {
        await editor.destroy()
        return
      }

      this.editor = editor
      loadDescription(editor, textarea, formatting)
      editor.model.document.on("change:data", () => {
        const paragraphs = readParagraphs(editor)
        textarea.value = plainText(paragraphs)
        formatting.value = JSON.stringify(paragraphs)
        textarea.dispatchEvent(new Event("input", {bubbles: true}))
      })

      // The textarea remains the form control used by LiveView.
      const focusEditor = document.activeElement === textarea
      this.el.classList.add("is-ready")
      if (focusEditor) editor.editing.view.focus()
    } catch (error) {
      await this.editor?.destroy()
      this.editor = null
      this.el.querySelector("[data-description-error]").hidden = false
      console.error("Could not initialize the work item description editor", error)
    }
  },

  destroyed() {
    this.editor?.destroy()
  },
}
