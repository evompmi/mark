import {
  CodeBlockLanguageSelector,
  EmojiSelector,
  en,
  FootnoteTool,
  ImageEditTool,
  ImagePathPicker,
  ImageResizeBar,
  ImageToolBar,
  InlineFormatToolbar,
  type IMuyaOptions,
  LinkTools,
  Muya,
  ParagraphFrontButton,
  ParagraphFrontMenu,
  ParagraphQuickInsertMenu,
  PreviewToolBar,
  TableChessboard,
  TableColumnToolbar,
  TableDragBar,
  TableRowColumMenu,
  wordCount
} from '@muyajs/core'
import darkTheme from '../../desktop/src/renderer/src/assets/themes/dark.theme.css?inline'
import darkCode from '../../desktop/src/renderer/src/assets/themes/prismjs/dark.theme.css?inline'
import { request } from './bridge'
import './style.css'

interface DocumentPayload {
  id: string
  markdown: string
  /** Folder that relative image paths start from; empty for an unsaved document. */
  directory: string
  options: Partial<IMuyaOptions>
}

interface Snapshot {
  id: string
  markdown: string
  words: number
}

declare global {
  interface Window {
    host: typeof host
    droppedFiles?: { name: string; path: string }[]
  }
}

window.addEventListener('error', (event) => {
  void request('scriptError', { message: String(event.message) })
})
window.addEventListener('unhandledrejection', (event) => {
  void request('scriptError', { message: String(event.reason) })
})

window.LOCAL_FILE_BASE = 'marktext-file://local'

const darkStyle = document.createElement('style')
darkStyle.media = '(prefers-color-scheme: dark)'
darkStyle.textContent = darkTheme + darkCode

const imageAction = ({ src }: { src: string }) => request('storeImage', { src })
const openLink = (href: string | null | undefined) => {
  if (href) void request('openLink', { href })
}

// The native menus own every shortcut.
const menuOwnsShortcuts = { keyboardShortcuts: false }

Muya.use(TableChessboard)
Muya.use(ParagraphQuickInsertMenu, menuOwnsShortcuts)
Muya.use(CodeBlockLanguageSelector)
Muya.use(EmojiSelector)
Muya.use(ImagePathPicker)
Muya.use(ImageEditTool, {
  imageAction,
  imagePathPicker: () => request('chooseImage', null),
  imagePathAutoComplete: async(path: string) =>
    (await request('completeImagePath', { path })).map(({ file, isDirectory }) => ({
      file,
      iconClass: isDirectory ? 'icon-folder' : 'icon-image',
      text: isDirectory ? `${file}/` : file
    }))
})
Muya.use(ImageResizeBar)
Muya.use(ImageToolBar)
Muya.use(InlineFormatToolbar, menuOwnsShortcuts)
Muya.use(ParagraphFrontButton)
Muya.use(ParagraphFrontMenu)
Muya.use(PreviewToolBar)
Muya.use(LinkTools, {
  jumpClick: (link: { href?: string | null } | null) => openLink(link?.href)
})
Muya.use(FootnoteTool)
Muya.use(TableColumnToolbar)
Muya.use(TableDragBar)
Muya.use(TableRowColumMenu)

let muya: Muya | null = null
let documentId = ''
// Loading a document also reports changes, and those are not the user's.
let isLoading = false

let keysSeen = 0
window.addEventListener('keydown', () => keysSeen++, true)

const focusedField = () => {
  const element = document.activeElement
  return element instanceof HTMLInputElement || element instanceof HTMLTextAreaElement
    ? element
    : null
}

const snapshot = (): Snapshot => {
  if (!muya) throw new Error('No document is loaded.')
  muya.flush()
  const markdown = muya.getMarkdown()
  return { id: documentId, markdown, words: wordCount(markdown).word }
}

const isDark = window.matchMedia('(prefers-color-scheme: dark)')
const themeOptions = (): Partial<IMuyaOptions> => ({
  mermaidTheme: isDark.matches ? 'dark' : 'default',
  vegaTheme: isDark.matches ? 'dark' : 'latimes'
})
isDark.addEventListener('change', () => muya?.setOptions(themeOptions(), true))

const createEditor = (payload: DocumentPayload) => {
  muya?.destroy()
  const element = document.createElement('div')
  document.querySelector('#scroller')!.replaceChildren(element)
  const editor = new Muya(element, {
    ...payload.options,
    ...themeOptions(),
    markdown: payload.markdown,
    locale: en,
    documentId: () => documentId,
    clipboardText: () => request('readClipboardText', null),
    clipboardWriteText: (text) => request('writeClipboardText', { text }),
    clipboardFilePath: () => request('readClipboardImagePath', null),
    fetchLinkHtml: (url) => request('fetchLinkHTML', { url }),
    imageAction,
    getPathForFile: (file) =>
      window.droppedFiles?.find(({ name }) => name === file.name)?.path ?? ''
  })
  editor.init({ focus: true })
  editor.on('json-change', () => {
    if (!isLoading) void request('changed', null)
  })
  editor.on(
    'format-click',
    ({ event, formatType, data }: { event: MouseEvent; formatType: string; data: unknown }) => {
      if (formatType === 'link' && (event.metaKey || editor.isReadOnly)) {
        openLink((data as { href?: string }).href)
      }
    }
  )
  return editor
}

const host = {
  /** Replaces the document and its undo history. Returns how the engine writes it back. */
  load(payload: DocumentPayload): Snapshot {
    isLoading = true
    try {
      documentId = payload.id
      window.DIRNAME = payload.directory || undefined
      muya = createEditor(payload)
      return snapshot()
    } finally {
      isLoading = false
    }
  },

  snapshot,

  keysSeen: () => keysSeen,

  /** After Save As, relative images start from the new folder. */
  setDirectory(directory: string) {
    window.DIRNAME = directory || undefined
    muya?.invalidateImageCache()
  },

  setOptions(options: Partial<IMuyaOptions>) {
    muya?.setOptions(options, true)
  },

  undo() {
    if (focusedField()) document.execCommand('undo')
    else muya?.undo()
  },

  redo() {
    if (focusedField()) document.execCommand('redo')
    else muya?.redo()
  },

  selectAll() {
    const field = focusedField()
    if (field) field.select()
    else muya?.selectAll()
  },

  format(type: string) {
    muya?.format(type)
  },

  paragraph(type: string) {
    muya?.updateParagraph(type)
  },

  run(
    name:
      | 'copyAsRich'
      | 'copyAsHtml'
      | 'pasteAsPlainText'
      | 'duplicate'
      | 'insertParagraph'
      | 'deleteParagraph'
      | 'focus'
  ) {
    void muya?.[name]()
  }
}

window.host = host
document.head.append(darkStyle)
void request('ready', null)
