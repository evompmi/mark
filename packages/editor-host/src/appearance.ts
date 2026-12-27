import type { IMuyaOptions } from '@muyajs/core'
import { isDarkThemeId, resolveMermaidTheme } from '../../desktop/src/common/theme'
import type { ViewerLabels } from './viewer'
import * as themes from '../../desktop/src/renderer/src/util/themeColor'

export interface Appearance {
  /** The file name of one of MarkText's themes, without its extension. */
  theme: string
  mermaidLightTheme: string
  mermaidDarkTheme: string
  /** Such as `80ch`; empty for the theme's own width. */
  editorLineWidth: string
  customCss: string
  hideScrollbar: boolean
  textDirection: 'ltr' | 'rtl'
  focusMode: boolean
  typewriter: boolean
  // For the source code editor. The visual editor has these among its options.
  sourceCodeLineNumbers: boolean
  codeFontFamily: string
  codeFontSize: number
  texMathDollars: boolean
  texMathGfm: boolean
  texMathSingleBackslash: boolean
  texMathDoubleBackslash: boolean
  /** MarkText's name for the language, such as `zh-CN`. */
  language: string
  viewerLabels: ViewerLabels
}

// The light theme is the engine's default, which only lacks these two names.
const LIGHT = ':root { --link-color: var(--linkColor); --blockquote-border-color: var(--blockquoteBorderColor); }'

const themeCss = (name: string) => {
  const key = name.replace(/-(\w)/g, (_, next: string) => next.toUpperCase())
  return (themes as Record<string, () => string>)[key]?.() ?? LIGHT
}

// In this order, so custom styles win.
const [themeStyle, layoutStyle, customStyle] = ['theme', 'layout', 'custom'].map((id) => {
  const element = document.createElement('style')
  element.id = `${id}-style`
  return element
})

export const applyStyles = (appearance: Appearance) => {
  const { theme, editorLineWidth, hideScrollbar, customCss, typewriter } = appearance
  document.head.append(themeStyle, layoutStyle, customStyle)
  themeStyle.textContent = `@media not print {\n${themeCss(theme)}\n}`
  layoutStyle.textContent = [
    // 100px is the horizontal padding.
    /^\d+(?:ch|px|%)$/.test(editorLineWidth) &&
      `:root { --editorAreaWidth: calc(100px + ${editorLineWidth}); --editor-area-width: calc(100px + ${editorLineWidth}); }`,
    hideScrollbar && '::-webkit-scrollbar { display: none; }'
  ]
    .filter(Boolean)
    .join('\n')
  customStyle.textContent = customCss
  document.body.classList.toggle('dark', isDarkThemeId(theme))
  document.body.classList.toggle('typewriter', typewriter)
}

export const themeOptions = ({ theme, mermaidLightTheme, mermaidDarkTheme }: Appearance) =>
  ({
    mermaidTheme: resolveMermaidTheme(theme, mermaidLightTheme, mermaidDarkTheme),
    vegaTheme: isDarkThemeId(theme) ? 'dark' : 'latimes'
  }) as Pick<IMuyaOptions, 'mermaidTheme' | 'vegaTheme'>
