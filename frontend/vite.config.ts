import react from '@vitejs/plugin-react'
import { defineConfig } from 'vite'

// HCMP is deployed as a real IRIS web application (doc/plan.md §4) — the production build's
// assets are served from "/hcmp/" by IRIS itself (Security.Applications, ServeFiles=1), not
// from a separate dev server/proxy. `base` reflects that for `vite build`; `vite dev` (if used
// for quick iteration) still proxies /api/hcmp to the discovery container and serves from "/".
export default defineConfig(({ command }) => ({
  plugins: [react()],
  base: command === 'build' ? '/hcmp/' : '/',
  server: {
    proxy: {
      '/api/hcmp': {
        target: 'http://localhost:52773',
        changeOrigin: true,
      },
    },
  },
}))
