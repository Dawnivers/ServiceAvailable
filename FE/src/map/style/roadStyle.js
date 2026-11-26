import Style from 'ol/style/Style.js';
import Stroke from 'ol/style/Stroke.js';

/** 路网：按 resolution 分档，索引即档位 */
const ROAD_LEVEL=[12,30,999]

const ROAD_TIERS = [
  { width: 2.2, core: '#37474F', casing: '#FFFFFF' },
  { width: 1.4, core: '#4E6070', casing: '#FFFFFF' },
  { width: 0.9, core: '#5B6B78', casing: '#FFFFFF' },
];

function tierOf(resolution) {
  const r = Number(resolution) || 0;

    //返回0，1，2 12-999
  for (let i = 0; i < ROAD_LEVEL.length; i += 1) {
    if (r <= ROAD_LEVEL[i]) return i;
    }
    
    //返回2 >999
  return ROAD_LEVEL.length - 1;
}

export function roadStyle(feature, resolution) {
  const tier = tierOf(resolution);// 当前地图分辨率对应哪个线宽档位？

  const c = ROAD_TIERS[tier];
  const styles = [
    new Style({
      stroke: new Stroke({ color: c.casing, width: c.width + 1.6 }),
    }),
    
    new Style({
      stroke: new Stroke({
        color: c.core,
        width: c.width,
        lineCap: 'round',
        lineJoin: 'round',
      }),
    }),
  ];

  return styles;
}
