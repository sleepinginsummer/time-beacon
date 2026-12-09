import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'
import tailwindcss from '@tailwindcss/vite'
import { VitePWA } from 'vite-plugin-pwa'
import { execSync } from 'node:child_process'

// 构建版本号 = 构建时间 + 提交号。
// 前端把它编译进 JS，启动时与服务器上的 /version.json 比对，不一致就提示更新。
const pad = (n: number) => String(n).padStart(2, '0')
const builtAt = new Date()
const stamp = `${builtAt.getFullYear()}${pad(builtAt.getMonth() + 1)}${pad(builtAt.getDate())}.${pad(builtAt.getHours())}${pad(builtAt.getMinutes())}`
let commit = ''
try {
  commit = execSync('git rev-parse --short HEAD', { stdio: ['ignore', 'pipe', 'ignore'] }).toString().trim()
} catch {
  // 非 git 环境（例如打包后的源码目录）只用时间戳
}
const APP_VERSION = commit ? `${stamp}+${commit}` : stamp

export default defineConfig({
  define: { __APP_VERSION__: JSON.stringify(APP_VERSION) },
  plugins: [
    react(),
    tailwindcss(),
    {
      name: 'emit-version-json',
      apply: 'build',
      // 输出 /version.json：已安装的 PWA 靠它发现服务器上有新版本。
      // 不放进 SW 预缓存（见下面 workbox.globIgnores），必须每次走网络拿。
      generateBundle() {
        this.emitFile({
          type: 'asset',
          fileName: 'version.json',
          source: `${JSON.stringify({ version: APP_VERSION, buildTime: builtAt.toISOString() })}\n`,
        })
      },
    },
    VitePWA({
      registerType: 'autoUpdate',
      manifest: {
        name: '订阅管理',
        short_name: '订阅管理',
        display: 'standalone',
        start_url: '/',
        theme_color: '#0f766e',
        background_color: '#f8fafc',
        icons: [{ src: '/favicon.svg', sizes: '512x512', type: 'image/svg+xml', purpose: 'any maskable' }],
      },
      workbox: {
        navigateFallback: '/',
        skipWaiting: true,
        clientsClaim: true,
        globIgnores: ['version.json'],
      },
    }),
  ],
  server: { proxy: { '/api': 'http://127.0.0.1:8080' } },
})
