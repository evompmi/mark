import type { Editor, EditorConfiguration, Position, TextMarker } from 'codemirror'
import CodeMirror from 'codemirror'
import 'codemirror/addon/selection/active-line'
import 'codemirror/lib/codemirror.css'
import 'codemirror/mode/meta'
import 'codemirror/theme/railscasts.css'
import { oneDarkThemes, railscastsThemes } from '../../desktop/src/common/theme'
import '../../desktop/src/renderer/src/assets/themes/codemirror/one-dark.css'
import '../../desktop/src/renderer/src/codeMirror/index.css'
import registerMarkdownMathMode from '../../desktop/src/renderer/src/codeMirror/markdownMathMode'
import registerMultiplexMode from '../../desktop/src/renderer/src/codeMirror/mltiplexMode'
import registerOverlayMode from '../../desktop/src/renderer/src/codeMirror/overlayMode'
import type { Appearance } from './appearance'
import type { Heading, SearchState } from './bridge'

registerOverlayMode(CodeMirror)
registerMultiplexMode(CodeMirror)
registerMarkdownMathMode(CodeMirror)

/** Everything needed to continue in another page. */
export interface SourceState {
  text: string
  /** The text at the last change of mode. The visual editor still has the same document. */
  entered: string
  anchor: Position
  head: Position
  scrollTop: number
  history?: unknown
}

export interface SearchOptions {
  isCaseSensitive: boolean
  isWholeWord: boolean
  isRegexp: boolean
}

interface Match {
  from: Position
  to: Position
  found: RegExpExecArray
}

interface Events {
  changed(): void
  searchChanged(state: SearchState): void
  activeHeadingChanged(id: string): void
}

const MATCH_LIMIT = 5000

/** Edits the Markdown text itself, with MarkText's own CodeMirror settings. */
export class SourceEditor {
  readonly entered: string
  private readonly editor: Editor
  private readonly element = document.createElement('div')
  private readonly resizes: ResizeObserver
  private headings: { line: number; heading: Heading }[] = []
  private marks: TextMarker[] = []
  private matches: Match[] = []
  private index = -1
  private query: { text: string; options: SearchOptions } | null = null
  // Loading text isn't the user's change.
  private isLoading = false

  constructor(
    state: SourceState,
    appearance: Appearance | null,
    readOnly: boolean,
    private readonly events: Events
  ) {
    this.entered = state.entered
    this.element.className = 'source-code'
    document.body.append(this.element)
    this.editor = CodeMirror(this.element, {
      value: state.text,
      lineWrapping: true,
      styleActiveLine: true,
      // Otherwise the line numbers would stay at the window's edge.
      fixedGutter: false,
      // These menu shortcuts are off in this mode, and must not fall back to CodeMirror's own.
      extraKeys: { 'Cmd-D': false, 'Cmd-U': false, 'Shift-Cmd-U': false },
      // Otherwise a file with other line breaks would come back changed.
      lineSeparator: '\n',
      readOnly
    } as EditorConfiguration)
    if (appearance) this.applyAppearance(appearance)
    if (state.history) this.editor.setHistory(state.history)
    this.editor.on('beforeChange', (_, change) => {
      if (change.origin === 'paste') change.update?.(undefined, undefined, change.text.join('\n').split(/\r\n?|\n/))
    })
    this.editor.focus()
    this.editor.setSelection(state.anchor, state.head, { scroll: false })
    this.editor.scrollTo(null, state.scrollTop)
    // CodeMirror ignores typing until it hears about the focus, and a page that opens in the
    // background never does.
    this.editor.getInputField().addEventListener('keydown', (event) => {
      if (!this.editor.state.focused) event.target?.dispatchEvent(new FocusEvent('focus'))
    }, true)
    this.editor.on('changes', () => {
      if (this.isLoading) return
      events.changed()
      if (this.query) {
        this.findMatches()
        events.searchChanged(this.searchState())
      }
    })
    this.editor.on('cursorActivity', () => this.updateActiveHeading())
    // Lines wrap differently after the window changes.
    this.resizes = new ResizeObserver(() => this.editor.refresh())
    this.resizes.observe(this.element)
  }

  close() {
    this.resizes.disconnect()
    this.element.remove()
  }

  get text() {
    return this.editor.getValue()
  }

  get selectedText() {
    return this.editor.getSelection()
  }

  get selection() {
    return { anchor: this.editor.getCursor('anchor'), focus: this.editor.getCursor('head') }
  }

  /** `withHistory` includes the undo steps. */
  state(withHistory: boolean): SourceState {
    return {
      text: this.text,
      entered: this.entered,
      anchor: this.editor.getCursor('anchor'),
      head: this.editor.getCursor('head'),
      scrollTop: this.editor.getScrollInfo().top,
      history: withHistory ? this.editor.getHistory() : undefined
    }
  }

  /** Replaces the text as one step that can be undone, keeping caret and scroll position. */
  replaceText(text: string) {
    const { anchor, head, scrollTop } = this.state(false)
    this.isLoading = true
    try {
      const last = this.editor.lastLine()
      this.editor.replaceRange(text, { line: 0, ch: 0 }, { line: last, ch: this.editor.getLine(last).length })
      this.editor.setSelection(anchor, head, { scroll: false })
      this.editor.scrollTo(null, scrollTop)
    } finally {
      this.isLoading = false
    }
  }

  applyAppearance(appearance: Appearance) {
    const { theme } = appearance
    const { editor } = this
    editor.setOption(
      'theme',
      railscastsThemes.includes(theme) ? 'railscasts' : oneDarkThemes.includes(theme) ? 'one-dark' : 'default'
    )
    editor.setOption('lineNumbers', appearance.sourceCodeLineNumbers)
    editor.setOption('direction', appearance.textDirection)
    editor.setOption('mode', {
      name: 'markdown-math',
      texMathDollars: appearance.texMathDollars,
      texMathGfm: appearance.texMathGfm,
      texMathSingleBackslash: appearance.texMathSingleBackslash,
      texMathDoubleBackslash: appearance.texMathDoubleBackslash
    } as unknown as string)
    const wrapper = editor.getWrapperElement()
    wrapper.style.fontFamily = appearance.codeFontFamily
    wrapper.style.fontSize = `${appearance.codeFontSize}px`
    editor.refresh()
  }

  setReadOnly(readOnly: boolean) {
    this.editor.setOption('readOnly', readOnly)
  }

  focus() {
    this.editor.focus()
  }

  undo() {
    this.editor.undo()
  }

  redo() {
    this.editor.redo()
  }

  selectAll() {
    this.editor.execCommand('selectAll')
  }

  /** Scrolls to the caret. */
  reveal() {
    this.scrollTo(this.editor.getCursor())
  }

  select(anchor: Position, head: Position) {
    this.editor.setSelection(anchor, head, { scroll: false })
    this.scrollTo(anchor)
  }

  private scrollTo({ line, ch }: Position) {
    const { top } = this.editor.charCoords({ line, ch }, 'local')
    this.editor.scrollTo(null, Math.max(0, top - this.editor.getScrollInfo().clientHeight / 3))
  }

  // MARK: Outline

  outline(): Heading[] {
    this.headings = findHeadings(this.text)
    this.updateActiveHeading()
    return this.headings.map(({ heading }) => heading)
  }

  revealHeading(id: string) {
    const found = this.headings.find(({ heading }) => heading.id === id)
    if (found) this.select({ line: found.line, ch: 0 }, { line: found.line, ch: 0 })
  }

  private updateActiveHeading() {
    const { line } = this.editor.getCursor()
    this.events.activeHeadingChanged(this.headings.findLast((entry) => entry.line <= line)?.heading.id ?? '')
  }

  // MARK: Search

  searchState(): SearchState {
    return { index: this.index, count: this.matches.length }
  }

  search(text: string, options: SearchOptions, select: boolean): SearchState {
    this.query = text ? { text, options } : null
    const caret = this.editor.getCursor('from')
    this.findMatches()
    this.index = this.matches.findIndex(({ from }) => CodeMirror.cmpPos(from, caret) >= 0)
    if (this.index < 0 && this.matches.length) this.index = 0
    this.showMatches(select)
    return this.searchState()
  }

  find(direction: 'previous' | 'next'): SearchState {
    const count = this.matches.length
    if (count) {
      this.index = (this.index + (direction === 'next' ? 1 : -1) + count) % count
      this.showMatches(true)
    }
    return this.searchState()
  }

  replace(replacement: string, all: boolean): SearchState {
    const targets = all ? this.matches : this.matches.slice(this.index, this.index + 1)
    this.editor.operation(() => {
      for (const { from, to, found } of [...targets].reverse()) {
        // Only a regular expression can refer to its groups.
        const text = this.query?.options.isRegexp ? expand(replacement, found) : replacement
        this.editor.replaceRange(text, from, to)
      }
    })
    this.findMatches()
    if (this.index >= this.matches.length) this.index = this.matches.length ? 0 : -1
    this.showMatches(true)
    return this.searchState()
  }

  endSearch() {
    this.query = null
    this.findMatches()
  }

  private pattern() {
    const { text, options } = this.query!
    const source = options.isRegexp ? text : text.replace(/[\\^$.*+?()[\]{}|]/g, '\\$&')
    return new RegExp(options.isWholeWord ? `\\b(?:${source})\\b` : source, options.isCaseSensitive ? 'gm' : 'gim')
  }

  private findMatches() {
    this.matches = []
    if (this.query) {
      const { text } = this
      let line = 0
      let lineStart = 0
      const position = (index: number) => {
        for (let end = text.indexOf('\n', lineStart); end >= 0 && end < index; end = text.indexOf('\n', lineStart)) {
          line++
          lineStart = end + 1
        }
        return { line, ch: index - lineStart }
      }
      for (const found of text.matchAll(this.pattern())) {
        if (!found[0]) continue
        const from = position(found.index)
        this.matches.push({ from, to: position(found.index + found[0].length), found })
        if (this.matches.length === MATCH_LIMIT) break
      }
    }
    if (this.index >= this.matches.length) this.index = this.matches.length - 1
    this.showMatches(false)
  }

  private showMatches(select: boolean) {
    this.editor.operation(() => {
      this.marks.forEach((mark) => mark.clear())
      this.marks = this.matches.map(({ from, to }, index) =>
        this.editor.markText(from, to, { className: index === this.index ? 'source-match current' : 'source-match' }))
    })
    const match = this.matches[this.index]
    if (select && match) this.select(match.from, match.to)
  }
}

/** Fills in `$1`, `$<name>`, `$&` and `$$`. */
const expand = (replacement: string, found: RegExpExecArray) =>
  replacement.replace(/\$(?:([$&])|(\d{1,2})|<([^>]*)>)/g, (whole, sign, number, name) => {
    if (sign) return sign === '$' ? '$' : found[0]
    if (name !== undefined) return found.groups?.[name] ?? ''
    return Number(number) > 0 && Number(number) < found.length ? (found[Number(number)] ?? '') : whole
  })

/** Finds `# Heading` and underlined headings outside code blocks and front matter. */
export const findHeadings = (text: string) => {
  const lines = text.split('\n')
  const found: { line: number; heading: Heading }[] = []
  let fence = ''
  let start = 0
  if (/^---\s*$/.test(lines[0])) {
    const end = lines.findIndex((line, index) => index > 0 && /^---\s*$/.test(line))
    if (end > 0) start = end + 1
  }
  const add = (line: number, content: string, level: number) => {
    const label = content.replace(/!?\[([^\]]*)\]\([^)]*\)/g, '$1').replace(/[*_`~]/g, '').trim()
    found.push({ line, heading: { id: `line-${found.length}`, text: label, level } })
  }
  for (let index = start; index < lines.length; index++) {
    const line = lines[index]
    const mark = /^ {0,3}(`{3,}|~{3,})/.exec(line)?.[1]
    if (fence) {
      if (mark && mark.startsWith(fence) && /^ {0,3}[`~]+\s*$/.test(line)) fence = ''
      continue
    }
    if (mark) {
      fence = mark
      continue
    }
    const heading = /^ {0,3}(#{1,6})(?:[ \t]+(.*?))?(?:[ \t]+#+)?[ \t]*$/.exec(line)
    if (heading) {
      add(index, heading[2] ?? '', heading[1].length)
      continue
    }
    const underline = /^ {0,3}(=+|-+)[ \t]*$/.exec(line)?.[1]
    const above = index > start ? lines[index - 1] : ''
    if (underline && /\S/.test(above) && !/^( {4}|\t| {0,3}([#>|]|[-*+][ \t]|\d+[.)][ \t]|[-=]+[ \t]*$))/.test(above)) {
      add(index - 1, above, underline[0] === '=' ? 1 : 2)
    }
  }
  return found
}

/**
 * The same place in another version of the text. The visual editor writes Markdown in its own
 * style, so lines can move and change a little.
 */
export const samePlace = ({ line, ch }: Position, from: string, to: string): Position => {
  const source = from.split('\n')
  const target = to.split('\n')
  const wanted = source[line]?.trim() ?? ''
  const offset = ch - (source[line]?.search(/\S|$/) ?? 0)
  // Empty lines are everywhere, so their number says more than their content.
  let best = Math.min(line, target.length - 1)
  if (wanted) {
    const order = source.slice(0, line).filter((text) => text.trim() === wanted).length
    const places = target.flatMap((text, index) => (text.trim() === wanted ? [index] : []))
    best = places[Math.min(order, places.length - 1)] ?? best
  }
  const text = target[best] ?? ''
  return { line: best, ch: Math.min(Math.max(0, text.search(/\S|$/) + offset), text.length) } as Position
}
