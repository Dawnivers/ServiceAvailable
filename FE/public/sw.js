/**
 * 前端瓦片缓存（Service Worker）。
 *
 * 地位：叠在浏览器 HTTP 缓存之上的第二层，也是唯一一层「断网还能用」的缓存。
 *       它不影响冷启动（第一次访问时 SW 还没接管），只改善第二次及以后。
 *
 * 三条设计约束（照着实现，别顺手放宽）：
 *   ① 只接管 /api/tiles/ 的 GET，其它请求一律放行。
 *      —— 连 index.html / JS / CSS 一起缓存，就会出现「改了代码看不到效果」，
 *         排查时极难定位，所以这里刻意不做全站缓存。
 *   ② 失效靠 URL 里的 ?v=<版本号>，不靠时间。
 *      版本号变 = 新 URL = 新缓存条目；旧条目在 activate 里按前缀删掉。
 *   ③ 策略用 stale-while-revalidate：先给缓存（立刻有画面），后台再发一次更新。
 *      地图平移/缩放要的是「马上有东西」，晚几百毫秒的数据更新无感。
 *
 * 调试入口：DevTools → Application → Cache Storage → mvt-tiles-v1
 */

// 改这个字符串 = 清空全部瓦片缓存（换版本号之外的第二把扫帚）
const TILE_CACHE = 'mvt-tiles-v1';

// 缓存名前缀：activate 时只删同前缀的旧缓存，不碰别人的 Cache Storage
const TILE_CACHE_PREFIX = 'mvt-tiles-';

// 只接管这一个路径
const TILE_PATH_PREFIX = '/api/tiles/';

// ── 安装：立刻进入等待态，避免用户必须关掉所有标签页才生效 ────────────────
self.addEventListener('install', () => {
  self.skipWaiting();
});

// ── 激活：清掉旧版本缓存，然后接管已经打开的页面 ────────────────────────
self.addEventListener('activate', (event) => {
  event.waitUntil(
    (async () => {
      const keys = await caches.keys();
      await Promise.all(
        keys
          .filter((k) => k.startsWith(TILE_CACHE_PREFIX) && k !== TILE_CACHE)
          .map((k) => caches.delete(k)),
      );
      await self.clients.claim();
    })(),
  );
});

// ── 拦截：只处理瓦片请求 ────────────────────────────────────────────────
self.addEventListener('fetch', (event) => {
  const req = event.request;

  // 只处理 GET（瓦片本来就是 GET）
  if (req.method !== 'GET') return;

  const url = new URL(req.url);

  // 跨域的（天地图、GeoServer 直连等）不碰，免得把 CORS 玩坏
  if (url.origin !== self.location.origin) return;

  // 只认 /api/tiles/
  if (!url.pathname.startsWith(TILE_PATH_PREFIX)) return;

  // ★ respondWith 和 waitUntil 都必须在 handler 里同步调用：
  //   放进 async 函数里 await 之后再调，事件可能已结束，会抛 InvalidStateError。
  //   所以 handleTile 不返回 Response，而是返回「响应用哪张」+「后台更新的生命周期」。
  const { response, background } = handleTile(req);

  event.respondWith(response);
  event.waitUntil(background);
});

/**
 * 单张瓦片的取数逻辑。
 *
 * 返回两个 promise：
 *   response   —— 交给 respondWith，决定这次给浏览器什么
 *   background —— 交给 waitUntil，保证后台更新不会被提前回收
 */
function handleTile(req) {
  const cacheReady = caches.open(TILE_CACHE);

  // 不管有没有缓存都发一次网络请求 —— 这就是 SWR 的 "revalidate"
  const network = cacheReady.then((cache) =>
    fetch(req).then((res) => {
      // 200 有内容、204 空瓦片 —— 两种都要存，否则空瓦片每次都要回源
      if (res.ok) {
        // put 失败（配额满、响应不可缓存）不能影响本次返回，所以单独 catch
        cache.put(req, res.clone()).catch(() => {});
      }
      return res;
    }),
  );

  const response = cacheReady
    .then((cache) => cache.match(req))
    .then((cached) => cached || network) // 有缓存先给缓存；没有就等网络
    .catch(
      () =>
        // 断网且无缓存：给 504。OpenLayers 当作加载失败，
        // 图层配了 useInterimTilesOnError:false，不会崩也不会拿模糊瓦片顶替
        new Response(null, { status: 504, statusText: 'Offline' }),
    );

  // 吞掉网络侧的失败，避免未处理的 rejection 触发 waitUntil 报错
  const background = network.then(
    () => {},
    () => {},
  );

  return { response, background };
}

// ── 手动清理：页面里 navigator.serviceWorker.controller.postMessage({type:'CLEAR_TILES'}) ──
self.addEventListener('message', (event) => {
  if (event.data?.type !== 'CLEAR_TILES') return;
  event.waitUntil(caches.delete(TILE_CACHE));
});
