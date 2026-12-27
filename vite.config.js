import { cpSync } from 'node:fs'
import path from 'node:path'
import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'

// https://vite.dev/config/
export default defineConfig(({command}) => ({
  plugins: [react(), {
    name: 'bundle-widget-icons',
    apply: 'build',
    writeBundle({ dir }) {
      cpSync('public/control-icons', path.join(dir, 'control-icons'), { recursive: true })
      // The app reads the starting layout from here, so Brim has it before any window opens.
      cpSync('public/everyday-layout.json', path.join(dir, 'everyday-layout.json'))
    },
  }],
  // Production builds bundle only what is copied above.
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
