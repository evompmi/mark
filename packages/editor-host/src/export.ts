import type { Muya } from '@muyajs/core'
import { exportStyledHTML, type HeaderFooterPart } from '../../desktop/src/renderer/src/util/exportHtml'
import { getCssForOptions, type PdfCssOptions } from '../../desktop/src/renderer/src/util/pdf'

export interface ExportOptions extends PdfCssOptions {
  type: 'pdf' | 'print' | 'styledHtml'
  title: string
  direction: 'ltr' | 'rtl'
  /** The style sheet of the user's own theme, if one is chosen. */
  themeCss?: string
  tocTitle: string
  tocIncludeTopHeading: boolean
  header?: HeaderFooterPart
  footer?: HeaderFooterPart
  headerFooterStyled?: boolean
}

declare global {
  /** What the desktop app's modules expect from its preload script. */
  interface Window {
    electron?: { process: { platform: string } }
    path: { join: (...parts: string[]) => string }
    marktext?: { paths: { userDataPath: string } }
    fileUtils: {
      isFile: (path: string) => Promise<boolean>
      readFile: (path: string) => Promise<string | Uint8Array>
    }
  }
}

const joinPaths = (...parts: string[]) => {
  const joined: string[] = []
  for (const part of parts.join('/').split('/')) {
    if (part === '..') joined.pop()
    else if (part && part !== '.') joined.push(part)
  }
  return `/${joined.join('/')}`
}

// As in `index.html`. The document is untrusted here too.
const POLICY =
  '<meta http-equiv="Content-Security-Policy" content="default-src \'none\'; style-src \'unsafe-inline\'; font-src data:; img-src * data: blob: marktext-file:">'

/** On paper, the end of a long line can't be scrolled to. */
const WRAPPED_CODE = '.markdown-body pre code{white-space:pre-wrap!important;overflow-wrap:anywhere}'

export const exportHtml = async(muya: Muya, markdown: string, options: ExportOptions) => {
  const { type, title, direction, themeCss, tocTitle, tocIncludeTopHeading, header, footer, headerFooterStyled } = options
  window.path = { join: joinPaths }
  window.marktext = { paths: { userDataPath: '' } }
  window.fileUtils = {
    isFile: () => Promise.resolve(themeCss !== undefined),
    readFile: () => Promise.resolve(themeCss ?? '')
  }
  // The margins come from Swift, and WebKit would add these.
  const css = (await getCssForOptions(options)).replace(/@page[^{]*\{[^}]*\}/g, '')
  const html = await exportStyledHTML(muya, markdown, {
    title,
    extraCss: type === 'styledHtml' ? css : css + WRAPPED_CODE,
    tocOptions: { tocTitle, tocIncludeTopHeading },
    header,
    footer,
    headerFooterStyled,
    dir: direction
  })
  if (type === 'styledHtml') return html
  // The page for printing can only read local pictures through this address.
  return html
    .replace('<head>', () => `<head>${POLICY}`)
    .replace(/(<img\b[^>]*?\ssrc=")file:\/\//gi, '$1marktext-file://local')
}
