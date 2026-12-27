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
  type TState,
  wordCount
} from '@muyajs/core'
import { findActiveHeadingSlug } from '../../desktop/src/renderer/src/util/findActiveHeading'
import {
  getTocHeadingScrollTop,
  TOP_LEVEL_HEADINGS_SELECTOR
} from '../../desktop/src/renderer/src/util/tocNavigation'
import { type Appearance, applyStyles, themeOptions } from './appearance'
import { type Heading, request, type SearchState } from './bridge'
import './style.css'

interface DocumentPayload {
  id: string
  markdown: string
  /** Folder that relative image paths start from; empty for an unsaved document. */
  directory: string
  options: Partial<IMuyaOptions>
  /** A `ViewState` or `EditorState` as JSON, to continue where another page stopped. */
  state: string
}

interface ViewState {
  selection: ReturnType<Muya['getSelectionState']>
  folds: ReturnType<Muya['getHeadingFoldState']>
  scrollTop: number
}

interface EditorState extends ViewState {
  // Undo steps refer to exact blocks, which reading the Markdown again might not give.
  blocks: TState[]
  history: ReturnType<Muya['getHistory']>
}

interface Position {
  line: number
  ch: number
}

interface SearchOptions {
  isCaseSensitive: boolean
  isWholeWord: boolean
  isRegexp: boolean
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
let appearance: Appearance | null = null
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

const scroller = document.querySelector<HTMLElement>('#scroller')!

// MARK: Outline

let headings: Heading[] = []
let activeHeading = ''
let outlineTimer = 0

const sendOutline = () => {
  if (!muya) return
  const next = muya.getTOC().map(({ slug, content, lvl }) => ({ id: slug, text: content, level: lvl }))
  if (JSON.stringify(next) === JSON.stringify(headings)) return
  headings = next
  void request('outlineChanged', { headings })
}

const scheduleOutline = () => {
  window.clearTimeout(outlineTimer)
  outlineTimer = window.setTimeout(sendOutline, 200)
}

const headingElements = () => scroller.querySelectorAll(TOP_LEVEL_HEADINGS_SELECTOR)

const updateActiveHeading = (caretTop: number) => {
  const elements = headingElements()
  const positions = headings.map(({ id }, index) => ({
    slug: id,
    // A folded heading has no position.
    top: elements[index]?.getClientRects().length ? elements[index].getBoundingClientRect().top : null
  }))
  const id = findActiveHeadingSlug(positions, caretTop) ?? ''
  if (id === activeHeading) return
  activeHeading = id
  void request('activeHeadingChanged', { id })
}

// MARK: Scrolling

/** Pixels kept between the caret and the top and bottom edges. */
const CARET_MARGIN = 100
// Finding text selects it, and scrolls by its own rules.
let isSearching = false

/** Where typewriter mode keeps the line being written, in pixels from the top. */
const TYPEWRITER_LINE = 320

const followCaret = (y: number) => {
  if (appearance?.typewriter && !muya?.isReadOnly) {
    // Smaller corrections would make the text shake.
    if (Math.abs(y - TYPEWRITER_LINE) > 2) {
      scrollTo(scroller.scrollTop + y - TYPEWRITER_LINE)
    }
    return
  }
  if (scroller.clientHeight - y < CARET_MARGIN) {
    scroller.scrollTop += y - (scroller.clientHeight - CARET_MARGIN)
  } else if (y < CARET_MARGIN) {
    scroller.scrollTop += y - CARET_MARGIN
  }
}

const scrollTo = (top: number) => {
  // Animations don't run while the window is covered.
  scroller.scrollTo({ top, behavior: document.hidden ? 'auto' : 'smooth' })
}

const scrollToCenter = (element: Element) => {
  muya?.revealElement(element)
  const { top, bottom } = element.getBoundingClientRect()
  if (top < 20 || bottom > scroller.clientHeight - 20) {
    scroller.scrollTop += top - scroller.clientHeight / 2
  }
}

// MARK: Search

const searchState = (): SearchState => {
  const search = muya?.editor.searchModule
  return { index: search?.index ?? -1, count: search?.matches.length ?? 0 }
}

const runSearch = (operation: (editor: Muya) => void): SearchState => {
  if (!muya) return { index: -1, count: 0 }
  isSearching = true
  try {
    operation(muya)
  } finally {
    isSearching = false
  }
  return searchState()
}

const revealMatch = () => {
  const match = scroller.querySelector('.mu-highlight')
  if (match) scrollToCenter(match)
}

const patternError = (pattern: string): SearchState['error'] => {
  try {
    return new RegExp(pattern).test('') ? 'matchesNothing' : undefined
  } catch {
    return 'invalid'
  }
}

// MARK: State

/** What the reader sees, apart from the text itself. */
const viewState = (): ViewState => ({
  selection: muya?.getSelectionState() ?? null,
  folds: muya?.getHeadingFoldState() ?? [],
  scrollTop: scroller.scrollTop
})

const restoreView = (editor: Muya, { selection, folds, scrollTop }: ViewState) => {
  editor.setHeadingFoldState(folds)
  // The file can have changed since, and then the selection may no longer exist.
  if (selection) editor.setSelection(selection)
  editor.flush()
  scroller.scrollTop = scrollTop
}

// MARK: Appearance

/** Draws the document again. That can report changes, which are not the user's. */
const redraw = (editor: Muya, options: Partial<IMuyaOptions>) => {
  editor.flush()
  const wasLoading = isLoading
  isLoading = true
  try {
    editor.setOptions(options, true)
    editor.flush()
  } finally {
    isLoading = wasLoading
  }
}

const applyAppearance = (next: Appearance) => {
  const previous = appearance
  appearance = next
  applyStyles(next)
  scroller.dir = next.textDirection
  if (!muya) return
  muya.setFocusMode(next.focusMode)
  const options = themeOptions(next)
  if (!previous || JSON.stringify(options) !== JSON.stringify(themeOptions(previous))) {
    // Diagrams are drawn in the theme's colours.
    redraw(muya, options)
  }
  if (next.typewriter && !previous?.typewriter) {
    const selection = document.getSelection()
    if (selection?.rangeCount) followCaret(selection.getRangeAt(0).getBoundingClientRect().top)
  }
}

const createEditor = (payload: DocumentPayload, blocks?: TState[]) => {
  muya?.destroy()
  const element = document.createElement('div')
  scroller.replaceChildren(element)
  const editor = new Muya(element, {
    ...payload.options,
    ...(appearance && { ...themeOptions(appearance), focusMode: appearance.focusMode }),
    markdown: payload.markdown,
    json: blocks,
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
    scheduleOutline()
  })
  editor.on('selection-change', ({ selection }: { selection?: { context: { cursorCoords?: { y: number } | null } } | null }) => {
    const y = selection?.context.cursorCoords?.y
    if (y == null || isLoading) return
    updateActiveHeading(y)
    if (!isSearching) followCaret(y)
  })
  editor.on('search-refreshed', () => void request('searchChanged', searchState()))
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
      const state = payload.state ? (JSON.parse(payload.state) as Partial<EditorState>) : null
      muya = createEditor(payload, state?.blocks)
      headings = []
      activeHeading = ''
      if (state?.history) muya.setHistory(state.history)
      if (state) restoreView(muya, state as ViewState)
      sendOutline()
      return snapshot()
    } finally {
      isLoading = false
    }
  },

  snapshot,

  viewState: () => JSON.stringify(viewState()),

  /** Everything `load` needs to continue in another page as if nothing had happened. */
  state(): Snapshot & { view: string; state: string } {
    const current = snapshot()
    if (!muya) throw new Error('No document is loaded.')
    const view = viewState()
    const state: EditorState = { ...view, blocks: muya.getState(), history: muya.getHistory() }
    return { ...current, view: JSON.stringify(view), state: JSON.stringify(state) }
  },

  setReadOnly(readOnly: boolean) {
    muya?.setReadOnly(readOnly)
  },

  /**
   * Shows a newer version of the same file, keeping the caret and scroll position.
   * Undo brings the previous text back. Returns null, and changes nothing, if the text is no longer `expected`.
   */
  reload(markdown: string, expected: string | null): Snapshot | null {
    if (!muya || (expected !== null && snapshot().markdown !== expected)) return null
    isLoading = true
    try {
      const caret = muya.getCursorOffset()
      const top = scroller.scrollTop
      muya.replaceContent(markdown)
      if (caret) muya.setCursorByOffset(caret)
      scroller.scrollTop = top
      sendOutline()
      return snapshot()
    } finally {
      isLoading = false
    }
  },

  /** Selects a range of the Markdown source and scrolls to it. */
  select(anchor: Position, focus: Position) {
    if (!muya) return
    isLoading = true
    try {
      muya.setCursorByOffset({ anchor, focus })
      muya.flush()
    } finally {
      isLoading = false
    }
    sendOutline()
    const node = document.getSelection()?.anchorNode
    const element = node instanceof Element ? node : node?.parentElement
    if (!element) return
    scrollToCenter(element)
    updateActiveHeading(element.getBoundingClientRect().top)
  },

  revealHeading(id: string) {
    const element = headingElements()[headings.findIndex((heading) => heading.id === id)]
    if (!element) return
    muya?.revealElement(element)
    scrollTo(getTocHeadingScrollTop(scroller, element))
  },

  selectedText: () => muya?.getSearchSelection() ?? '',

  /** An empty text removes the highlights. `select` moves to the first match after the caret. */
  search(text: string, options: SearchOptions, select: boolean): SearchState {
    const error = text && options.isRegexp ? patternError(text) : undefined
    const state = runSearch((editor) => {
      editor.setSearchVisible(true)
      editor.search(error ? '' : text, { ...options, selectHighlight: select })
    })
    if (select) revealMatch()
    return error ? { index: -1, count: 0, error } : state
  },

  find(direction: 'previous' | 'next'): SearchState {
    const state = runSearch((editor) => editor.find(direction))
    revealMatch()
    return state
  },

  replace(replacement: string, options: SearchOptions, all: boolean): SearchState {
    const state = runSearch((editor) =>
      editor.replace(replacement, { ...options, isSingle: !all, fromSelection: true }))
    revealMatch()
    return state
  },

  endSearch() {
    runSearch((editor) => editor.setSearchVisible(false))
  },

  keysSeen: () => keysSeen,

  /** After Save As, relative images start from the new folder. */
  setDirectory(directory: string) {
    window.DIRNAME = directory || undefined
    muya?.invalidateImageCache()
  },

  setAppearance: applyAppearance,

  /**
   * Some options change how the document is written. Returns it from just before and just after,
   * so that nothing typed can fall in between.
   */
  setOptions(options: Partial<IMuyaOptions>): { before: string; after: Snapshot } {
    const before = snapshot().markdown
    if (muya) redraw(muya, options)
    scheduleOutline()
    return { before, after: snapshot() }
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
void request('ready', null)
