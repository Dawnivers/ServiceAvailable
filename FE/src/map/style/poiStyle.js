import Style from 'ol/style/Style.js';
import Icon from 'ol/style/Icon.js';
import CircleStyle from 'ol/style/Circle.js';
import Fill from 'ol/style/Fill.js';
import Stroke from 'ol/style/Stroke.js';


const CATEGORY_ICON = {
  school: '/icons/xuexiao.svg',
  hospital: '/icons/yiyuan.svg',
  mall: '/icons/shangchangtubiao-.svg',
  park: '/icons/gongyuan.svg',
};



export function poiStyle(feature) {
  const category = feature.get('category');
  const src = CATEGORY_ICON[category];

  if (!src) {
    return undefined;   // 未知类别：不画
  }

  return new Style({
    image: new Icon({
      src,                    // ← 交给 OL：它内部会 new Image、监听加载
      scale: 0.42,
      anchor: [0.5, 0.5],
      declutterMode: 'none',
    }),
  });
}