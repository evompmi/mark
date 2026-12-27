import { fileURLToPath } from 'node:url'
import { defineConfig } from 'vitest/config'

// Node 25 has a `localStorage` of its own, which hides the one from jsdom.
const ownStorage = process.allowedNodeEnvironmentFlags.has('--experimental-webstorage')

export default defineConfig({
  resolve: { alias: { '@': fileURLToPath(new URL('src/marktext', import.meta.url)) } },
  test: {
    environment: 'jsdom',
    include: ['test/**/*.spec.ts'],
    globals: true,
    // Otherwise every style sheet reads as an empty text.
    css: { include: /themes\// },
    execArgv: ownStorage ? ['--no-experimental-webstorage'] : []
  }
})
