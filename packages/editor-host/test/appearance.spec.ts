import { Muya } from '@muyajs/core'
import { afterEach, beforeAll, describe, expect, it, vi } from 'vitest'
import type { Appearance } from '../src/appearance'

const light = {
  theme: 'light',
  mermaidLightTheme: 'default',
  mermaidDarkTheme: 'dark',
  editorLineWidth: '80ch',
  customCss: 'p { color: red }',
  hideScrollbar: false,
  textDirection: 'ltr',
  focusMode: false,
  typewriter: false,
  language: 'en'
} as Appearance

const load = (markdown: string) => window.host.load({
  id: 'a', markdown, directory: '', options: {}, source: false, state: ''
})

const writtenStyles = async(change: () => void) => {
  const changed = new Set<string>()
  const observer = new MutationObserver((records) => {
    for (const { target, addedNodes } of records) {
      changed.add((target as Element).id || [...addedNodes].map((node) => (node as Element).id).join())
    }
  })
  observer.observe(document.head, { childList: true, subtree: true, characterData: true })
  change()
  await Promise.resolve()
  observer.disconnect()
  return [...changed]
}

beforeAll(async() => {
  document.body.innerHTML = '<div id="scroller"></div>'
  vi.stubGlobal('ResizeObserver', class { observe() {} unobserve() {} disconnect() {} })
  Object.assign(window, {
    webkit: { messageHandlers: { host: { postMessage: () => Promise.resolve(null) } } }
  })
  await import('../src/main')
  window.host.setAppearance(light)
})

afterEach(() => {
  vi.restoreAllMocks()
  window.host.setAppearance(light)
})

describe('setAppearance', () => {
  it('writes no style sheet when nothing changed', async() => {
    expect(await writtenStyles(() => window.host.setAppearance({ ...light }))).toEqual([])
    expect(await writtenStyles(() => window.host.setAppearance({ ...light, focusMode: true }))).toEqual([])
  })

  it('writes only the style sheets that changed', async() => {
    expect(await writtenStyles(() => window.host.setAppearance({ ...light, customCss: '' }))).toEqual(['custom-style'])
    expect(await writtenStyles(() => window.host.setAppearance({ ...light, theme: 'dark' }))).toContain('theme-style')
  })

  it('keeps the custom styles last, so that they win', async() => {
    const late = document.createElement('style')
    document.head.append(late)
    window.host.setAppearance({ ...light, theme: 'dark' })
    expect(document.head.lastElementChild?.id).toBe('custom-style')
    late.remove()
  })

  it('switches to a dark theme without drawing a document that has no diagrams', () => {
    load('# Title\n\ntext\n')
    const title = document.querySelector('h1')
    const setOptions = vi.spyOn(Muya.prototype, 'setOptions')
    window.host.setAppearance({ ...light, theme: 'dark' })
    expect(setOptions).toHaveBeenCalledExactlyOnceWith({ mermaidTheme: 'dark', vegaTheme: 'dark' })
    expect(document.querySelector('h1')).toBe(title)
    expect(document.body.classList.contains('dark')).toBe(true)
    expect(document.querySelector('#theme-style')?.textContent).toContain('--editorBgColor')
  })

  it('draws a document with a diagram again, wherever the diagram is', () => {
    load('- item\n\n  ```mermaid\n  graph TD\n  ```\n')
    const setOptions = vi.spyOn(Muya.prototype, 'setOptions')
    window.host.setAppearance({ ...light, theme: 'dark' })
    expect(setOptions).toHaveBeenCalledExactlyOnceWith({ mermaidTheme: 'dark', vegaTheme: 'dark' }, true)
  })

  it('does not draw again between two light themes', () => {
    load('```mermaid\ngraph TD\n```\n')
    const setOptions = vi.spyOn(Muya.prototype, 'setOptions')
    window.host.setAppearance({ ...light, theme: 'graphite' })
    expect(setOptions).not.toHaveBeenCalled()
  })
})
