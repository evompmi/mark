import { fileURLToPath } from 'node:url'
import { defineConfig } from 'vite'

export default defineConfig({
  base: './',
  // The desktop app's own modules use this name.
  resolve: { alias: { '@': fileURLToPath(new URL('../desktop/src/renderer/src', import.meta.url)) } },
  build: { target: 'safari18', outDir: 'dist', emptyOutDir: true, chunkSizeWarningLimit: 5000 }
})
