import ImageLayer from 'ol/layer/Image.js';
import ImageWMS from 'ol/source/ImageWMS.js';
import TileLayer from 'ol/layer/Tile.js';
import TileWMS from 'ol/source/TileWMS.js';

/**
 * ══════════════════════════════════════════════════════════════════
 * WMS 图层工厂 —— 2026-11-06 定稿：**按「有没有标签」分开选方式**
 *
 *   admin_area / grid_500m  →  TileWMS   （纯面/点，无标签）
 *   poi                     →  ImageWMS  （有名称标签）
 *
 * 为什么不统一用 TileWMS（曾经试过，又退回来了）：
 *   瓦片是按 256×256 独立渲染再拼的。poi_icons.sld 在比例尺 ≤1:12000 时
 *   给每个点画名称标签，而**标签放不下就整条不画**——像
 *   「中南财经政法大学(南湖校区)东区」这种长名字，居中在点位上动辄跨 200px，
 *   压在瓦片边缘就整条消失。实测同一块地：整屏渲染出 4 条标签，
 *   切成两片瓦片拼起来只剩 1 条。
 *
 *   GeoServer 本来有解：`tiled=true` + `tilesorigin` 会按 3×3 metatile 渲染再裁切，
 *   让标签跨瓦片连续。但文档写明**瓦片必须严格 256×256**，
 *   而本机浏览器是 125% 缩放，OpenLayers 实际发的是 WIDTH=320，
 *   实测加了这个参数两张图 md5 完全相同 —— 参数被忽略，等于没加。
 *   所以这条路在当前环境下走不通，POI 只能用整屏。
 *
 * 那整屏会不会慢？热态实测（1024×768，含图标+标签）：
 *   Z11 全市 0.43s / Z13 0.12s / Z15 0.15s / Z17 0.056s
 *   窗口内单张 320 瓦片约 0.024s，但一次视口要十几张并发，
 *   折算下来差距不大 —— 而 0.15s 的等待，用户感知不到"灰图"。
 *
 * ★ 真正让用户觉得"等很久"的是另一件事：
 *   GeoServer 容器内存曾经跑到 1018MB / 上限 1074MB（-Xmx 却只有 700m），
 *   贴顶跑会持续 GC，一次出图从 0.15s 变成 1.25s。
 *   已在 docker-compose 里把 -Xmx 提到 900m、容器上限提到 1.4G。
 *   改完实测 RSS 457MB / 1367MB，GC 不再抖。
 * ══════════════════════════════════════════════════════════════════
 */

/**
 * 区划面（wuhan:admin_area）—— 无标签，用瓦片：平移回来能命中缓存，
 * 而且一片片补齐比"整屏等一张"观感更好。
 *
 * @param {string} [className] 图层容器的 CSS 类，给「分析模式去色」用。
 *   只有传了同一个类名的图层才会一起被 grayscale；
 *   POI 层不传，所以图钉在分析模式下仍然是彩色的。
 */
export function createAdminLayer(map, url, layer, id, className) {
  const adminLayer = new TileLayer({
    ...(className ? { className } : {}),
    properties: { id: id },
    source: new TileWMS({
      url: url /* /geoserver/wuhan/wms*/,
      params: {
        LAYERS: layer /*wuhan:admin_area*/,
        VERSION: '1.1.1',
        TRANSPARENT: true,
      },
      serverType: 'geoserver',
    }),
    opacity: 0.7, //透明度
  });
  map.addLayer(adminLayer);
  return adminLayer
}

/**
 * 创建 POI 图层（wuhan:poi）。
 *
 * ★ 用 ImageWMS 不用 TileWMS：见文件头注释，瓦片会把跨边界的名称标签整条丢掉。
 *
 * ★ 故意不挂 className: 'ol-layer-base'：
 *   分析模式下底图/注记/区划一起变灰，POI 图钉必须保持彩色，
 *   否则"灰底 + 灰点"看不出设施分布，红色缓冲圈也没有对比。
 *   （见 roadmap §2.4.1「地图变灰但分析要素突出」）
 */
export function createPOILayer(map, url, layer,id) {
  const poiLayer = new ImageLayer({
    properties: { id: id },
    source: new ImageWMS({
      url: url /* /geoserver/wuhan/wms*/,
      params: {
        LAYERS: layer /*wuhan:poi*/,
        VERSION: '1.1.1',
        FORMAT: 'image/png',
        STYLES: 'wuhan:poi_icons', // ★ 显式指定，否则可能用默认样式
        TRANSPARENT: true, // ★ 不设 true 会盖住底图（白底）
      },
      serverType: 'geoserver',
      /**
       * ★ ratio 1.5 → 1（2026-11-06）
       *
       * ratio 让 OL 多画一圈留边，好处是缩放时旧图够大、不用立刻重画。
       * 但它的实际代价比字面大得多——OL 会把请求尺寸对齐到瓦片网格的整数倍，
       * 实测浏览器 125% 缩放、视口约 1423px 时，发出去的是：
       *     ratio 1.5 → WIDTH=2668 × HEIGHT=1341  = 3.58 M 像素 / 405 KB
       *     ratio 1   → WIDTH=1334 × HEIGHT=670   = 0.89 M 像素 / 172 KB
       * 即像素降到 25%、响应体降到 42%。
       *
       * 实测服务端耗时只从 0.246s 降到 0.187s（像素不是主导项，POI 图层
       * 有约 0.14s 的固定开销，SLD 层削不动），但**省下的 233 KB 传输**
       * 在公网链路上值 0.2~0.3 秒——对"第一次访问"这是实打实的。
       *
       * 代价：缩放瞬间图片会被拉伸一点，糊的幅度比原来小一半。
       */
      ratio: 1,
    }),
    opacity: 1.0, //透明度
  });
  map.addLayer(poiLayer);
  return poiLayer
}

/**
 * 创建格网热力图层（wuhan:grid_500m）—— 纯面，无标签，用瓦片。
 *
 * @param {string} style  SLD 样式名，**必须带工作区前缀**（如 wuhan:grid_total）。
 *   不带前缀时 GeoServer 会静默回落到默认样式 —— 结果是一张灰图，不报错。
 * @param {string} [className] 传 'ol-layer-base' 让它跟随分析模式一起变灰。
 *
 * ★ className 必须挂在图层上，不能写进 TileWMS 的 options：
 *   source 不认识这个键，写了会被忽略，图层永远是彩色的。
 * ★ 透明度默认 0.8：热力图是"面"，1.0 会把底图完全盖死。
 */
export function createHeatLayer(map, url, layer, id, style, className) {
  const heatLayer = new TileLayer({
    ...(className ? { className } : {}),
    properties: { id: id },
    source: new TileWMS({
      url: url /* /geoserver/wuhan/wms*/,
      params: {
        LAYERS: layer /*wuhan:grid_500m*/,
        VERSION: '1.1.1',
        FORMAT: 'image/png',
        STYLES: style, // ★ wuhan:grid_total / grid_school / ...
        TRANSPARENT: true, // ★ 不设 true 会用白底把底图盖住
      },
      serverType: 'geoserver',
    }),
    opacity: 0.8,
  });
  map.addLayer(heatLayer);
  return heatLayer
}

