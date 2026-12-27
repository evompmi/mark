import { defineConfig, type Plugin } from 'vite'

/** KaTeX lists each font in three formats. WebKit only ever takes the first, WOFF2. */
const onlyWoff2: Plugin = {
  name: 'katex-only-woff2',
  enforce: 'pre',
  transform: {
    filter: { id: /katex(\.min)?\.css/ },
    handler: (css) => css.replace(/,\s*url\([^)]*\.(?:woff|ttf)\)\s*format\([^)]*\)/g, '')
  }
}

export default defineConfig({
  base: './',
  plugins: [onlyWoff2],
  build: { target: 'safari18', outDir: 'dist', emptyOutDir: true, chunkSizeWarningLimit: 5000 }
})
