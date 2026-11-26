import Style from 'ol/style/Style.js';
import Stroke from 'ol/style/Stroke.js';

/** 路网：按 resolution 分档，索引即档位 */
const ROAD_LEVEL=[12,30,999]

const ROAD_TIERS = [
  { width: 2.2, core: '#6745e6', casing: '#FFFFFF' },
  { width: 1.4, core: '#b924df', casing: '#FFFFFF' },
  { width: 0.9, core: '#810de0', casing: '#FFFFFF' },
];


const STYLES = ROAD_TIERS.map(({ width, core, casing }) => [
  new Style({
    stroke: new Stroke({ color: casing, width: width + 1.6 }),
  }),
  new Style({
    stroke: new Stroke({
      color: core,
      width,
      lineCap: 'round',
      lineJoin: 'round',
    }),
  }),
]);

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
  return STYLES[tierOf(resolution)];
}
