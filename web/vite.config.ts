import react from '@vitejs/plugin-react'
import { readFileSync } from 'node:fs'
import { defineConfig } from 'vite'
import { viteSingleFile } from 'vite-plugin-singlefile'

const isSingleFile = process.env.SINGLEFILE === '1'
const pkg = JSON.parse(readFileSync(new URL('./package.json', import.meta.url), 'utf8')) as { version?: string }
const appVersion = pkg.version || '1.1.0'

export default defineConfig({
  base: './',
  define: {
    __APP_VERSION__: JSON.stringify(appVersion),
  },
  plugins: isSingleFile ? [react(), viteSingleFile()] : [react()],
  server: {
    fs: {
      // Allow importing shared SQL schema from ../supabase/schema.sql
      allow: ['..'],
    },
  },
  build: {
    outDir: isSingleFile ? 'dist-standalone' : 'dist',
    emptyOutDir: true,
    rollupOptions: isSingleFile
      ? undefined
      : {
          output: {
            manualChunks(id) {
              if (id.includes('node_modules/react-dom') || id.includes('node_modules/react/')) {
                return 'vendor-react'
              }
              if (id.includes('node_modules/lucide-react')) {
                return 'vendor-icons'
              }
              return undefined
            },
          },
        },
  },
})
