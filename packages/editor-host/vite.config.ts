import { defineConfig } from 'vite'

export default defineConfig({
  base: './',
  build: { target: 'safari18', outDir: 'dist', emptyOutDir: true, chunkSizeWarningLimit: 5000 }
})
