import {
  de,
  en,
  es,
  fr,
  it,
  ja,
  ko,
  nl,
  pl,
  pt,
  ru,
  tr,
  zhCN,
  zhTW,
  CodeBlockLanguageSelector,
  EmojiSelector,
  FootnoteTool,
  ImageEditTool,
  ImagePathPicker,
  ImageResizeBar,
  ImageToolBar,
  InlineFormatToolbar,
  type IMuyaOptions,
  LinkTools,
  type ISelectionChangePayload,
  Muya,
  ParagraphFrontButton,
  ParagraphFrontMenu,
  ParagraphQuickInsertMenu,
  PreviewToolBar,
  SelectionType,
  TableChessboard,
  TableColumnToolbar,
  TableDragBar,
  TableRowColumMenu,
  type TState,
  wordCount
} from '@muyajs/core'
import {
  getTocHeadingScrollTop,
  TOP_LEVEL_HEADINGS_SELECTOR
} from './marktext/util/tocNavigation'
import { headingAbove } from './activeHeading'
import { type Appearance, applyStyles, themeOptions } from './appearance'
import type { ExportOptions } from './export'
import { type Heading, request, type SearchState } from './bridge'
import { samePlace, type SearchOptions, SourceEditor, type SourceState } from './source'
import { closeViewer, type DiagramPayload, viewDiagram, viewImage } from './viewer'
import './style.css'

interface DocumentPayload {
  id: string
  markdown: string
  /** Folder that relative image paths start from; empty for an unsaved document. */
  directory: string
  options: Partial<IMuyaOptions>
  /** Whether to show the Markdown source. */
  source: boolean
  /** A `ViewState` or `EditorState` as JSON, to continue where another page stopped. */
  state: string
}

interface ViewState {
  selection: ReturnType<Muya['getSelectionState']>
  folds: ReturnType<Muya['getHeadingFoldState']>
  scrollTop: number
  /** The place in the source, while that is shown. */
  source?: Partial<SourceState>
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

/** While this exists, its text is the document and Muya waits behind it. */
let source: SourceEditor | null = null
/** What Muya showed when the source took its place. */
let hiddenView: ViewState | null = null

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
  const markdown = source ? source.text : muya.getMarkdown()
  return { id: documentId, markdown, words: wordCount(markdown).word }
}

const scroller = document.querySelector<HTMLElement>('#scroller')!

// MARK: Outline

let headings: Heading[] = []
let activeHeading = ''
/** The entries of `headings` for the elements that show them. */
let headingIds = new WeakMap<Element, string>()
let outlineTimer = 0

const sendOutline = () => {
  if (!muya) return
  const next = source
    ? source.outline()
    : muya.getTOC().map(({ slug, content, lvl }) => ({ id: slug, text: content, level: lvl }))
  const isUnchanged = JSON.stringify(next) === JSON.stringify(headings)
  headings = next
  if (!source) linkHeadings()
  if (isUnchanged) return
  void request('outlineChanged', { headings })
}

const scheduleOutline = () => {
  window.clearTimeout(outlineTimer)
  outlineTimer = window.setTimeout(sendOutline, 200)
}

const headingElements = () => scroller.querySelectorAll(TOP_LEVEL_HEADINGS_SELECTOR)

const linkHeadings = () => {
  const elements = headingElements()
  headingIds = new WeakMap()
  // Otherwise the document has changed since the outline was made, and a new outline will follow.
  if (elements.length !== headings.length) return
  headings.forEach(({ id }, index) => headingIds.set(elements[index], id))
}

const updateActiveHeading = (caret: Node | null) => {
  const heading = headingAbove(caret)
  if (!heading) return setActiveHeading('')
  // Drawing the document again replaces its elements.
  if (!headingIds.has(heading)) linkHeadings()
  const id = headingIds.get(heading)
  if (id !== undefined) setActiveHeading(id)
}

const setActiveHeading = (id: string) => {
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
const viewState = (): ViewState => {
  if (source && hiddenView) {
    const { anchor, head, scrollTop } = source.state(false)
    return { ...hiddenView, source: { anchor, head, scrollTop } }
  }
  return {
    selection: muya?.getSelectionState() ?? null,
    folds: muya?.getHeadingFoldState() ?? [],
    scrollTop: scroller.scrollTop
  }
}

const restoreView = (editor: Muya, { selection, folds, scrollTop }: ViewState) => {
  editor.setHeadingFoldState(folds)
  // The file can have changed since, and then the selection may no longer exist.
  if (selection) editor.setSelection(selection)
  editor.flush()
  scroller.scrollTop = scrollTop
}

// MARK: Source code

let layoutTimer = 0

const openSource = (state: SourceState, readOnly: boolean) => {
  hiddenView = viewState()
  document.body.classList.add('source-mode')
  source = new SourceEditor(state, appearance, readOnly, {
    changed() {
      void request('changed', null)
      scheduleOutline()
    },
    searchChanged: (search) => void request('searchChanged', search),
    activeHeadingChanged: setActiveHeading
  })
  // The caret has just moved, and WebKit looks at its old place a moment later. In a large document
  // without a layout that takes seconds, so the layout has to stay until then.
  layoutTimer = window.setTimeout(() => document.body.classList.add('source-only'))
}

const closeSource = () => {
  source?.close()
  source = null
  hiddenView = null
  window.clearTimeout(layoutTimer)
  document.body.classList.remove('source-mode', 'source-only')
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
  source?.applyAppearance(next)
  scroller.dir = next.textDirection
  if (!muya) return
  muya.setFocusMode(next.focusMode)
  const options = themeOptions(next)
  if (!previous || JSON.stringify(options) !== JSON.stringify(themeOptions(previous))) {
    // Diagrams are drawn in the theme's colours. Everything else gets them from the style sheets.
    if (scroller.querySelector('.mu-diagram-block')) redraw(muya, options)
    else muya.setOptions(options)
  }
  if (next.typewriter && !previous?.typewriter) {
    const selection = document.getSelection()
    if (selection?.rangeCount) followCaret(selection.getRangeAt(0).getBoundingClientRect().top)
  }
}

const locales = [en, de, es, fr, it, ja, ko, nl, pl, pt, ru, tr, zhCN, zhTW]

const createEditor = (payload: DocumentPayload, blocks?: TState[]) => {
  muya?.destroy()
  const element = document.createElement('div')
  scroller.replaceChildren(element)
  const editor = new Muya(element, {
    ...payload.options,
    ...(appearance && { ...themeOptions(appearance), focusMode: appearance.focusMode }),
    markdown: payload.markdown,
    json: blocks,
    locale: locales.find(({ name }) => name === appearance?.language) ?? en,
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
  editor.on('selection-change', ({ selection }: ISelectionChangePayload) => {
    const y = selection?.context.cursorCoords?.y
    if (selection?.kind !== SelectionType.TEXT || y == null || isLoading) return
    updateActiveHeading(selection.context.focusBlock.domNode ?? null)
    if (!isSearching) followCaret(y)
  })
  editor.on('search-refreshed', () => void request('searchChanged', searchState()))
  editor.on(
    'format-click',
    ({ event, formatType, data }: { event: MouseEvent; formatType: string; data: unknown }) => {
      if (formatType === 'link' && (event.metaKey || editor.isReadOnly)) {
        openLink((data as { href?: string }).href)
      } else if (formatType === 'image' && event.metaKey && appearance) {
        viewImage(data as string, appearance.viewerLabels)
      }
    }
  )
  editor.on('preview-image', ({ data }: { data: string }) => {
    if (appearance) viewImage(data, appearance.viewerLabels)
  })
  editor.on('preview-diagram', (payload: DiagramPayload) => {
    if (appearance) viewDiagram(editor, payload, appearance.viewerLabels)
  })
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
      closeViewer()
      closeSource()
      muya = createEditor(payload, state?.blocks)
      headings = []
      activeHeading = ''
      if (state?.history) muya.setHistory(state.history)
      if (state) restoreView(muya, state as ViewState)
      if (payload.source) {
        const start = { line: 0, ch: 0 }
        openSource(
          { entered: payload.markdown, anchor: start, head: start, scrollTop: 0, ...state?.source, text: payload.markdown },
          payload.options.readOnly === true
        )
      }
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
    const state: EditorState = {
      ...view,
      source: source?.state(true),
      blocks: muya.getState(),
      history: muya.getHistory()
    }
    return { ...current, view: JSON.stringify(view), state: JSON.stringify(state) }
  },

  setReadOnly(readOnly: boolean) {
    muya?.setReadOnly(readOnly)
    source?.setReadOnly(readOnly)
  },

  /**
   * Switches between the visual editor and the Markdown source. Returns the document as written
   * just before and just after.
   * @param saved The text of the file, which the source shows if the document still reads `savedMarkdown`.
   */
  setSource(show: boolean, saved: string, savedMarkdown: string): { before: string; after: Snapshot } {
    const before = snapshot().markdown
    if (!muya || show === (source !== null)) return { before, after: snapshot() }
    closeViewer()
    isLoading = true
    try {
      if (show) {
        const text = before === savedMarkdown ? saved : before
        const caret = muya.getCursorOffset()
        const place = (position: Position | null | undefined) =>
          position ? samePlace(position, before, text) : { line: 0, ch: 0 }
        runSearch((editor) => editor.setSearchVisible(false))
        openSource(
          { text, entered: text, anchor: place(caret?.anchor), head: place(caret?.focus), scrollTop: 0 },
          muya.isReadOnly
        )
        source!.reveal()
      } else {
        const { text, entered, selection } = source!
        closeSource()
        // Without changes, the undo steps still fit.
        if (text !== entered) muya.replaceContent(text)
        const markdown = muya.getMarkdown()
        muya.focus()
        muya.setCursorByOffset({
          anchor: samePlace(selection.anchor, text, markdown),
          focus: samePlace(selection.focus, text, markdown)
        })
        muya.flush()
        const node = document.getSelection()?.anchorNode
        const element = node instanceof Element ? node : node?.parentElement
        if (element && scroller.contains(element)) scrollToCenter(element)
      }
      sendOutline()
      return { before, after: snapshot() }
    } finally {
      isLoading = false
    }
  },

  /**
   * Shows a newer version of the same file, keeping the caret and scroll position.
   * Undo brings the previous text back. Returns null, and changes nothing, if the text is no longer `expected`.
   */
  reload(markdown: string, expected: string | null): Snapshot | null {
    if (!muya || (expected !== null && snapshot().markdown !== expected)) return null
    if (source) {
      source.replaceText(markdown)
      sendOutline()
      return snapshot()
    }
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
    if (source) return source.select(anchor, focus)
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
    updateActiveHeading(element)
  },

  revealHeading(id: string) {
    if (source) return source.revealHeading(id)
    const element = headingElements()[headings.findIndex((heading) => heading.id === id)]
    if (!element) return
    muya?.revealElement(element)
    scrollTo(getTocHeadingScrollTop(scroller, element))
  },

  selectedText: () => source ? source.selectedText : muya?.getSearchSelection() ?? '',

  /** An empty text removes the highlights. `select` moves to the first match after the caret. */
  search(text: string, options: SearchOptions, select: boolean): SearchState {
    const error = text && options.isRegexp ? patternError(text) : undefined
    if (source) {
      const state = source.search(error ? '' : text, options, select)
      return error ? { ...state, error } : state
    }
    const state = runSearch((editor) => {
      editor.setSearchVisible(true)
      editor.search(error ? '' : text, { ...options, selectHighlight: select })
    })
    if (select) revealMatch()
    return error ? { index: -1, count: 0, error } : state
  },

  find(direction: 'previous' | 'next'): SearchState {
    if (source) return source.find(direction)
    const state = runSearch((editor) => editor.find(direction))
    revealMatch()
    return state
  },

  replace(replacement: string, options: SearchOptions, all: boolean): SearchState {
    if (source) return source.replace(replacement, all)
    const state = runSearch((editor) =>
      editor.replace(replacement, { ...options, isSingle: !all, fromSelection: true }))
    revealMatch()
    return state
  },

  endSearch() {
    if (source) source.endSearch()
    else runSearch((editor) => editor.setSearchVisible(false))
  },

  keysSeen: () => keysSeen,

  /** The document as a complete HTML file. */
  async exportHtml(options: ExportOptions): Promise<string> {
    if (!muya) throw new Error('No document is loaded.')
    const { exportHtml } = await import('./export')
    return exportHtml(muya, snapshot().markdown, options)
  },

  /** After Save As, relative images start from the new folder. */
  setDirectory(directory: string) {
    window.DIRNAME = directory || undefined
    muya?.invalidateImageCache()
  },

  /** Inserts a picture at the caret, as if it had been pasted. */
  pasteImage(path: string) {
    void muya?.pasteImage(path)
  },

  reloadImages() {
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
    if (source) source.undo()
    else if (focusedField()) document.execCommand('undo')
    else muya?.undo()
  },

  redo() {
    if (source) source.redo()
    else if (focusedField()) document.execCommand('redo')
    else muya?.redo()
  },

  selectAll() {
    const field = focusedField()
    if (source) source.selectAll()
    else if (field) field.select()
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
