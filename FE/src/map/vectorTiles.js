import VectorTileLayer from 'ol/layer/VectorTile.js';
import VectorTileSource from 'ol/source/VectorTile.js';
import MVT from 'ol/format/MVT.js';
import { poiStyle } from './style/poiStyle.js';
import { gridStyle } from './style/gridStyle.js';
import { roadStyle } from './style/roadStyle.js';

export const Z = { grid: 12, road: 20, poi: 30 };

export const MIN_ZOOM = { poi: 12, grid: 8, road: 10 };
export const TILE_MIN_ZOOM = { poi: 13, grid: 7, road: 11 };

/**
 * @param {import('ol/Map').default} map
 * @param {{
 *   id: string,            // store 里的键，同时写进 layer.properties.id 供命中筛选用
 *   layerName: string,     // = SQL 里 ST_AsMVT(f.*, 'xxx') 的图层名
 *   style: Function,       // (feature, resolution) => Style | Style[] | undefined
 *   zIndex?: number,       // 点线面的图层 层级
 *   minZoom?: number,      // 视图 zoom  小于这个zoom就不显示
 *   tileMinZoom?: number,  // 瓦片 z
 * }} opts
 */
function createMvtLayer(map, opts) {
  const {
    id, layerName, style,
    zIndex = 0,
    minZoom = 0,
    tileMinZoom = 0,
  } = opts;

  const layer = new VectorTileLayer({
    properties: { id },
    zIndex,
    minZoom,

    // ★ declutter 保持默认 true，不要设 false：
    //   命中检测要读 declutteredFeatures，关掉就退化成 F3 那个「看得见点不中」的坑。
    //   真正的避让行为由每个样式的 declutterMode: 'none' 决定。
    declutter: true,

    preload: 0,                    // 不预取相邻瓦片：低 zoom 时预取等于自己制造流量
    cacheSize: 128,                // 默认 128，显式写出来方便后面按内存调
    useInterimTilesOnError: false, // 失败就空着，别把上一级模糊瓦片放大

    source: new VectorTileSource({
      format: new MVT({ layers: [layerName] }),
      url: `/api/tiles/${layerName}/{z}/{x}/{y}.pbf`,
      minZoom: tileMinZoom,
      maxZoom: 20,
    }),

    style,
  });

  map.addLayer(layer);
  return layer;
}


//点
export function createPoiMvtLayer(map, id) {
  const layer = createMvtLayer(map, {
    id,
    layerName: 'poi',
    style: poiStyle,
    zIndex: Z.poi,
    minZoom: MIN_ZOOM.poi,
    tileMinZoom: TILE_MIN_ZOOM.poi,
  });

  
  return layer;
}

//面
export function createGridMvtLayer(map, id) {
  const layer=createMvtLayer(map, {
    id,
    layerName: 'grid',
    style: gridStyle,
    zIndex: Z.grid,
    minZoom: MIN_ZOOM.grid,
    tileMinZoom: TILE_MIN_ZOOM.grid,
  });
  return layer

}

//线

export function createRoadMvtLayer(map, id) {
   const layer= createMvtLayer(map, {
    id,
    layerName: 'road',
    style: roadStyle,
    zIndex: Z.road,
    minZoom: MIN_ZOOM.road,
    tileMinZoom: TILE_MIN_ZOOM.road,
   });
  
  return layer
}