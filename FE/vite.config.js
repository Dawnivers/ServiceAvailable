import { fileURLToPath, URL } from 'node:url'

import { defineConfig } from 'vite'
import vue from '@vitejs/plugin-vue'
import vueDevTools from 'vite-plugin-vue-devtools'


// https://vite.dev/config/
export default defineConfig({
  plugins: [
    vue(),
    vueDevTools(),
  ],
  resolve: {
    alias: {
      '@': fileURLToPath(new URL('./src', import.meta.url)),
    },
  },
  server: {
    proxy: {
      '/geoserver': {
        target: 'http://localhost:8080', //转发到哪
        changeOrigin: true, //要不要改 Host 头（GeoServer 认这个）
      },
      '/api': {
        target: 'http://localhost:8094',
        changeOrigin: true,
},
    }
  },

  // ★ 本地验证 Service Worker 必须走 build + preview（dev 下刻意不注册 SW）。
  //   preview 不会继承 server.proxy，得再写一份，否则 /api 和 /geoserver 都会 404。
  preview: {
    proxy: {
      '/geoserver': { target: 'http://localhost:8080', changeOrigin: true },
      '/api': { target: 'http://localhost:8094', changeOrigin: true },
    },
  }
})
