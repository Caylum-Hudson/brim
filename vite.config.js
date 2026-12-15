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
    },
  }],
  // Production builds bundle only the control icons copied above.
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
