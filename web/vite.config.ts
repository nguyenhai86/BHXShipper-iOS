import react from '@vitejs/plugin-react'
import { defineConfig } from 'vite'
import { viteSingleFile } from 'vite-plugin-singlefile'

const isSingleFile = process.env.SINGLEFILE === '1'

export default defineConfig({
  base: './',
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
