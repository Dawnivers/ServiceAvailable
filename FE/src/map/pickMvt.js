const DEFAULT_LAYER_ID = 'poiMvt'; //图层id 自定义
const HIT_TOLERANCE = 8; //命中容差（像素）

export function pickMvtPoi(map, evt, opts = {}) {
  const layerId = opts.layerId ?? DEFAULT_LAYER_ID;
  const hitTolerance = opts.hitTolerance ?? HIT_TOLERANCE;

  // 没有像素就没有命中可言。

  if (!evt?.pixel) return null;

  let feature = null;

  map.forEachFeatureAtPixel(
    evt.pixel,
    (features, layer) => {
      feature = features;
      return true; // 返回真值 = 找到了，别继续往下层找
    },
    {
      //  只在这一个图层里找：否则管理面、热力面、绘制图形都会来抢命中
      layerFilter: (e) => e.get('id') === layerId,
      hitTolerance,
    },
  );

  if (!feature) return null;
  let geometry = null;

  const p = feature.getProperties();

  try {
    const geom = feature.getGeometry();

    if (geom && geom.getType() === 'Point') {
      const flat = geom.getOrientedFlatCoordinates(); //返回扁平坐标数组

      geometry = { type: 'Point', coordinates: [flat[0], flat[1]] };
    }
  } catch {
    geometry = null; // 几何坏了也别让点击整条挂掉：卡片照样能出
  }

  return {
    gid: Number(p.gid),
    id: String(p.gid),
    category: p.category,
    geometry,
    coordinate: evt.coordinate,
  };
}
