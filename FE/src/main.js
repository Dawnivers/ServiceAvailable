import { createApp } from 'vue'
import { createPinia } from 'pinia'

import App from './App.vue'
import router from './router'

import './style.css'

const app = createApp(App)

app.use(createPinia())
app.use(router)

app.mount('#app')

// ★ 只在生产构建里注册 Service Worker：
//   开发时 SW 会把旧瓦片缓存住，改代码/改数据都要手动清 Cache Storage 才生效，
//   属于「省 0.2 秒、浪费两小时」的典型坑。
//   Vite dev 下 import.meta.env.PROD 为 false，正好跳过。
//   本地验证：pnpm build && pnpm preview（vite.config.js 的 preview.proxy 已配好）。
if (import.meta.env.PROD && 'serviceWorker' in navigator) {
  window.addEventListener('load', () => {
    navigator.serviceWorker.register('/sw.js').catch(() => {
      // 注册失败（非 https/localhost、被策略禁用）不影响主流程：
      // 退回到纯浏览器 HTTP 缓存，功能照常
    })
  })
}
