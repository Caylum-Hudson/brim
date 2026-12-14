import { cpSync } from 'node:fs'
import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'

// https://vite.dev/config/
export default defineConfig(({command}) => ({
  plugins: [react(), {
    name: 'bundle-widget-icons',
    apply: 'build',
    writeBundle({ dir }) {
      cpSync('public/control-icons', dir + '/control-icons', { recursive: true })
    },
  }],
  // Leave the upstream script presets out of the installed app.
  publicDir: command === 'build' ? false : 'public',
  base: './', // Use relative paths for bundled app
  server: {
    port: 3001
  },
  build: {
    outDir: 'dist',
    emptyDirBeforeWrite: true
  }
}))
