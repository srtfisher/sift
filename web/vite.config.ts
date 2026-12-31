import react from '@vitejs/plugin-react'
import laravel from 'laravel-vite-plugin'
import { defineConfig } from 'vitest/config'

export default defineConfig({
  plugins: [laravel({ input: ['resources/css/app.css', 'resources/js/app.tsx'], refresh: true }), react()],
  test: { include: ['tests/js/**/*.test.{ts,tsx}'] },
})
