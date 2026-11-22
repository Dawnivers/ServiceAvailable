import { defineStore } from 'pinia';
import { BASE_MAPS, DEFAULT_BASE_MAP } from '@/map/basemaps.js';
import { HEAT_CATEGORIES, HEAT_DEFAULT_CATEGORY } from '@/map/heatmap.js';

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
    },
    opacity: { admin: 0.7, poi: 1, heat: 0.8, poiMvt: 1 },
    // 当前底图：'vector'（矢量）| 'image'（影像）
    // ★ 取值与 map/basemaps.js 的 URLS 键一一对应，加底图时两边一起加
    baseMap: DEFAULT_BASE_MAP,
    // 热力图类别：与 map/heatmap.js 的 HEAT_CATEGORIES[].key 对应
    heatCategory: HEAT_DEFAULT_CATEGORY,
  }),
  actions: {
    /**
     *  poi / poiMvt / heat 是同一批数据的三种看法，只允许开一个：
     *   poi    = GeoServer 渲染好的图钉（2015 做法，留作 W3 对照）
     *   poiMvt = 浏览器自己渲染的点（新路）
     *   heat   = 800m 可达密度的面
     *   同时开会互相压暗（半透明面盖点），所以进来就互斥。
     *   想要点回来，勾一下 POI 或 POI(MVT) 就行，另一个会自动让位。
     */
    toggle(id, next) {
      this.visible[id] = next;
      if (id === 'heat' && next) {
        this.visible.poi = false;
        this.visible.poiMvt = false;
      }
      if (id === 'poi' && next) {
        this.visible.heat = false;
        this.visible.poiMvt = false;
      }
      if (id === 'poiMvt' && next) {
        this.visible.heat = false;
        this.visible.poi = false;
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
