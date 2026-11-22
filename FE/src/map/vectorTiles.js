import VectorTileLayer from 'ol/layer/VectorTile.js';
import VectorTileSource from 'ol/source/VectorTile.js';
import MVT from 'ol/format/MVT.js';
import Style from 'ol/style/Style.js';
import CircleStyle from 'ol/style/Circle.js';
import Fill from 'ol/style/Fill.js';
import Stroke from 'ol/style/Stroke.js';

 /* 
 * vectorTiles —— POI 的矢量瓦片（MVT）图层工厂
 *
 * 和 WMS 那条路只差最后一段：
 *   WMS：浏览器 → /geoserver/wms?LAYERS=poi → GeoServer 启动 JVM 渲染 PNG → 贴图
 *   MVT：浏览器 → /api/tiles/poi/{z}/{x}/{y}.pbf → poi_mvt() → protobuf 字节
 *        → OL 在浏览器里解码成 Feature → Canvas 直接画
 *
 * 前者服务端把「像素」算好送来，后者只送「几何 + 属性」，样式留在客户端。 
 */

 const CATEGORY_COLOR = {
  school: '#1565C0',
  hospital: '#C62828',
  mall: '#EF6C00',
  park: '#2E7D32',
};

function styleFn(feature) {
  const color = CATEGORY_COLOR[feature.get('category')] 
  
    return new Style({
    image: new CircleStyle({
      radius: 4,
      fill: new Fill({ color }),
      stroke: new Stroke({ color: '#ffffff', width: 1 }),
      
      declutterMode: 'none',//不加这一行，MVT 图层上的点"看得见但永远点不中"
        
       // declutter 参与压盖避让：跟别人重叠时可能被自动隐藏
       //'obstacle'	自己不避让，但会挡住别人
       //''	完全不参与避让，永远画出来
    }),
  });
}


/**
 * @param {import('ol/Map').default} map
 * @param {string} id 图层的 store 键（同时写进 layer 的 properties，供排查用）
 */
export function createPoiMvtLayer(map, id) {
  const layer = new VectorTileLayer({
    // 和 wms.js 同一个约定：properties.id 让 watchController / 调试能认出来
    properties: { id },

    source: new VectorTileSource({
      
      format: new MVT({ layers: ['poi'] }),
      url: '/api/tiles/poi/{z}/{x}/{y}.pbf',
      // 其余全用默认值，且每个默认值都恰好是对的：
      //   projection  EPSG:3857  ← ST_TileEnvelope 也是 3857
      //   tileSize    512         ← 只影响网格粒度，MVT 语义与它无关
      // 注意 zDirection 是「整数级之间偏向用哪一级」，跟 y 方向无关，别拿它当 TMS 开关
    }),

    style: styleFn,

  });

  map.addLayer(layer);
  return layer;
}