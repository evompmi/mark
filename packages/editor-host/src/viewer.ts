import type { Muya } from '@muyajs/core'
import {
  type DiagramSource,
  exportDiagram,
  type ExportFormat,
  naturalSvgSize
} from '../../desktop/src/renderer/src/util/diagramExport'
import { ZoomPanController } from '../../desktop/src/renderer/src/util/zoomPan'
import { request } from './bridge'

export interface ViewerLabels {
  title: string
  close: string
  zoomIn: string
  zoomOut: string
  actualSize: string
  fit: string
  copy: string
  copied: string
  saveSvg: string
  savePng: string
}

export interface DiagramPayload {
  type: string
  code: string
  preview: HTMLElement
  label: string | null
}

declare global {
  interface Window {
    /** What `diagramExport.ts` expects from the desktop app's preload script. */
    diagram: {
      fetchPlantuml: (server: string, encoded: string, format: ExportFormat) => Promise<
        { ok: true; data: Uint8Array; mime: string } | { ok: false; error: string }
      >
    }
  }
}

const toBase64 = (data: Uint8Array) => {
  let binary = ''
  for (let start = 0; start < data.length; start += 0x8000) {
    binary += String.fromCharCode(...data.subarray(start, start + 0x8000))
  }
  return btoa(binary)
}

window.diagram = {
  async fetchPlantuml(server, encoded, format) {
    try {
      const data = await request('fetchImage', { url: `${server}/${format}/${encoded}` })
      return {
        ok: true,
        data: Uint8Array.from(atob(data), (character) => character.charCodeAt(0)),
        mime: format === 'svg' ? 'image/svg+xml' : 'image/png'
      }
    } catch (error) {
      return { ok: false, error: String(error) }
    }
  }
}

const ZOOM_STEP = 1.25
const PAN_STEP = 40
const FAST_PAN_STEP = 160
const COPIED_MILLISECONDS = 3000

/** Shows one image or diagram over the whole editor, as MarkText's `mediaViewer` does. */
class Viewer {
  private readonly element = document.createElement('div')
  private readonly toolbar = document.createElement('div')
  private readonly stage = document.createElement('div')
  private readonly level: HTMLButtonElement
  private readonly controller: ZoomPanController
  private isFitted = true

  constructor(
    name: string,
    content: HTMLElement,
    private readonly labels: ViewerLabels,
    private readonly source: string | DiagramSource,
    private readonly onClose: () => void
  ) {
    this.element.className = 'viewer'
    this.element.tabIndex = -1
    this.element.setAttribute('role', 'dialog')
    this.element.setAttribute('aria-modal', 'true')
    this.element.setAttribute('aria-label', name)
    this.toolbar.className = 'viewer-toolbar'
    this.stage.className = 'viewer-stage'
    this.stage.append(content)
    this.element.append(this.stage, this.toolbar)

    this.addButton('−', labels.zoomOut, () => this.zoom(1 / ZOOM_STEP))
    this.level = this.addButton('100%', labels.actualSize, () => this.actualSize())
    this.addButton('+', labels.zoomIn, () => this.zoom(ZOOM_STEP))
    this.addButton('⤢', labels.fit, () => this.fit())
    if (typeof source !== 'string') {
      this.addButton('SVG', labels.saveSvg, () => void this.save('svg'))
      this.addButton('PNG', labels.savePng, () => void this.save('png'))
    }
    const copyButton = this.addButton('⧉', labels.copy, () => void this.copy(copyButton))
    this.addButton('✕', labels.close, () => this.close())

    document.body.append(this.element)
    this.controller = new ZoomPanController(this.stage, content, {
      wheelSurface: this.element,
      onChange: ({ scale }) => {
        this.isFitted = false
        this.level.textContent = `${Math.round(scale * 100)}%`
      }
    })
    // Before the editor's own listeners, which would change the document.
    window.addEventListener('keydown', this.onKeyDown, true)
    // An image has no size until it has loaded.
    content.querySelectorAll('img').forEach((image) => image.addEventListener('load', this.fitAgain))
    content.addEventListener('load', this.fitAgain)
    window.addEventListener('resize', this.fitAgain)
    this.fit()
    this.element.focus()
  }

  close() {
    window.removeEventListener('keydown', this.onKeyDown, true)
    window.removeEventListener('resize', this.fitAgain)
    this.controller.destroy()
    this.element.remove()
    this.onClose()
  }

  private addButton(text: string, label: string, action: () => void) {
    const button = document.createElement('button')
    button.type = 'button'
    button.textContent = text
    button.title = label
    button.setAttribute('aria-label', label)
    button.addEventListener('click', action)
    this.toolbar.append(button)
    return button
  }

  private zoom(factor: number) {
    this.controller.zoomBy(factor)
  }

  private actualSize() {
    this.controller.actualSize()
  }

  private fit() {
    this.controller.fit()
    this.isFitted = true
  }

  private readonly fitAgain = () => {
    if (this.isFitted) this.fit()
  }

  private readonly onKeyDown = (event: KeyboardEvent) => {
    event.stopPropagation()
    const focused = document.activeElement
    const isOnButton = focused instanceof HTMLButtonElement && this.toolbar.contains(focused)
    // The browser turns these into a click.
    if (isOnButton && (event.key === 'Enter' || event.key === ' ')) return
    event.preventDefault()
    const step = event.shiftKey ? FAST_PAN_STEP : PAN_STEP
    switch (event.key) {
      case 'Escape': return this.close()
      case '+':
      case '=': return this.zoom(ZOOM_STEP)
      case '-': return this.zoom(1 / ZOOM_STEP)
      case '0': return this.fit()
      case '1': return this.actualSize()
      case 'ArrowLeft': return this.controller.panBy(step, 0)
      case 'ArrowRight': return this.controller.panBy(-step, 0)
      case 'ArrowUp': return this.controller.panBy(0, step)
      case 'ArrowDown': return this.controller.panBy(0, -step)
      case 'Tab': {
        const buttons = [...this.toolbar.querySelectorAll('button')]
        const current = buttons.indexOf(focused as HTMLButtonElement)
        const next = current < 0 ? (event.shiftKey ? -1 : 0) : current + (event.shiftKey ? -1 : 1)
        buttons.at(next % buttons.length)?.focus()
      }
    }
  }

  private async png() {
    return typeof this.source === 'string'
      ? null
      : toBase64((await exportDiagram(this.source, 'png', background())).data)
  }

  private async copy(button: HTMLButtonElement) {
    try {
      const data = await this.png()
      if (data) await request('copyImage', { data })
      else await request('copyImageFrom', { url: this.source as string })
      button.textContent = '✓'
      button.title = this.labels.copied
      window.setTimeout(() => {
        button.textContent = '⧉'
        button.title = this.labels.copy
      }, COPIED_MILLISECONDS)
    } catch (error) {
      void request('viewerFailed', { message: messageOf(error) })
    }
  }

  private async save(format: ExportFormat) {
    if (typeof this.source === 'string') return
    try {
      const { data, extension } = await exportDiagram(this.source, format, background())
      await request('saveImage', {
        name: `${this.source.type}-diagram.${extension}`,
        data: toBase64(data)
      })
    } catch (error) {
      void request('viewerFailed', { message: messageOf(error) })
    }
  }
}

const messageOf = (error: unknown) => error instanceof Error ? error.message : String(error)

const background = () =>
  getComputedStyle(document.body).getPropertyValue('--editorBgColor').trim() || '#ffffff'

let viewer: Viewer | null = null

export const closeViewer = () => viewer?.close()

const show = (name: string, content: HTMLElement, labels: ViewerLabels, source: string | DiagramSource) => {
  closeViewer()
  const previous = document.activeElement
  viewer = new Viewer(name, content, labels, source, () => {
    viewer = null
    void request('viewerChanged', { isOpen: false })
    if (previous instanceof HTMLElement) previous.focus()
  })
  void request('viewerChanged', { isOpen: true })
}

export const viewImage = (address: string, labels: ViewerLabels) => {
  // Muya reports local pictures as `file:`, which this page can't load.
  const url = address.replace(/^file:\/\//i, () => window.LOCAL_FILE_BASE ?? 'file://')
  const image = document.createElement('img')
  image.src = url
  image.draggable = false
  show(labels.title, image, labels, url)
}

export const viewDiagram = (editor: Muya, payload: DiagramPayload, labels: ViewerLabels) => {
  const { mermaidTheme, vegaTheme, plantumlServer, sequenceTheme } = editor.options
  const figure = document.createElement('figure')
  figure.className = 'mu-diagram-block viewer-diagram'
  const copy = payload.preview.cloneNode(true) as HTMLElement
  copy.removeAttribute('role')
  copy.removeAttribute('aria-label')
  const original = payload.preview.querySelector('svg')
  const svg = copy.querySelector('svg')
  // Diagrams fill the width of the text, which says nothing about their own size.
  if (original && svg) {
    const { width, height } = naturalSvgSize(original)
    svg.setAttribute('width', String(width))
    svg.setAttribute('height', String(height))
    svg.style.removeProperty('max-width')
  }
  figure.append(copy)
  show(payload.label ?? labels.title, figure, labels, {
    type: payload.type,
    code: payload.code,
    preview: payload.preview,
    mermaidTheme: mermaidTheme ?? 'default',
    vegaTheme: vegaTheme ?? 'latimes',
    plantumlServer: plantumlServer ?? '',
    sequenceTheme: sequenceTheme === 'simple' ? 'simple' : 'hand'
  })
}
