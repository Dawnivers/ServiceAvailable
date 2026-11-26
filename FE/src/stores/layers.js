import { defineStore } from 'pinia';
import { BASE_MAPS, DEFAULT_BASE_MAP } from '@/map/basemaps.js';
import { HEAT_CATEGORIES, HEAT_DEFAULT_CATEGORY } from '@/map/heatmap.js';

/**
 * 「同一批数据的几种看法」——同一时刻只允许开一个。
 *
 *   poi    = GeoServer 渲染好的图钉（2015 做法，留作 W3 对照）
 *   poiMvt = 浏览器自己渲染的点（新路）
 *   heat   = 800m 可达密度的面（WMS）
 *   gridMvt= 500m 格网的面（矢量瓦片，属性里直接带统计值）
 *
 * ★ 抽成数组，是因为原来三个 if 各写一对置 false：四层就是 12 行，
 *   加一层要改三处、还容易漏。
 * ★ roadMvt 不在表里：它是背景线，和别的层不是「替代关系」，允许共存。
 */
const DATA_LAYERS = ['poi', 'poiMvt', 'heat', 'gridMvt'];

export const useLayerStore = defineStore('layers', {
  state: () => ({
    // heat 默认关闭：热力图是"分析视角"，不该一进站就糊在底图上
    // Mvt点图默认关闭 wms点图默认开启
    visible: {
      base: true,
      anno: true,
      admin: true,
      poi: true,
      heat: false,
      poiMvt: false,
      gridMvt: false,     
      roadMvt: false,     
    },
    /**
     * ★ 这里的键与 visible 不必一一对应（base/anno 就没有），但「要能调透明度」的必须有。
     *   原因在 watchController.js:40 —— 它要 `if (id in store.opacity)` 才挂透明度钩子。
     *   缺键的后果不是报错，而是「滑块消失 + 图层恒为不透明」：
     *   App.vue 取到 undefined，LayerPanel 的 `layer.opacity != null` 直接为假。
     */
    opacity: {
      admin: 0.7,
      poi: 1,
      heat: 0.8,
      poiMvt: 1,
      gridMvt: 0.85,
      roadMvt: 0.9,
    },
    // 当前底图：'vector'（矢量）| 'image'（影像）
    // ★ 取值与 map/basemaps.js 的 URLS 键一一对应，加底图时两边一起加
    baseMap: DEFAULT_BASE_MAP,
    // 热力图类别：与 map/heatmap.js 的 HEAT_CATEGORIES[].key 对应
    heatCategory: HEAT_DEFAULT_CATEGORY,
  }),
  actions: {
    /**
     * 开一个「数据看法」就关掉其余的。
     *
     * ★ 一次点击会连带改多个键 → 多个 watcher 同时触发，
     *   这是正常的（各图层各自 setVisible，没有「事务」）。
     * ★ 只在 next === true 时排他：关掉某一层不该顺手把别的层打开。
     */
    toggle(id, next) {
      this.visible[id] = next;

      if (next && DATA_LAYERS.includes(id)) {
        for (const other of DATA_LAYERS) {
          if (other !== id) this.visible[other] = false;
        }
      }
    },
    setOpacity(id, v) {
      this.opacity[id] = v;
    },
    // 白名单校验：拼错的值会让 basemaps 回落到默认底图，
    // 但 store 里留个脏值更麻烦，这里直接拒收
    setBaseMap(v) {
      if (BASE_MAPS.includes(v)) this.baseMap = v;
    },
    // 同上：只有 heatmap.js 里声明过的 key 才收，避免拼错导致显示默认样式
    setHeatCategory(key) {
      if (HEAT_CATEGORIES.some((c) => c.key === key)) this.heatCategory = key;
    },
  },
});
