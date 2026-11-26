import Style from 'ol/style/Style.js';
import Fill from 'ol/style/Fill.js';
import Stroke from 'ol/style/Stroke.js';

const GRID_LEVEL = [ 2, 8, 23, 64];           // 4个上界 → 5档（第 0 档 = 0 值，不画）
const GRID_RAMP = ['#FFF3E0', '#FFD699', '#FFAB5E', '#F5752F', '#C93A1D']; // 档 1..5

function bucketOf(v) {
  const n = Number(v);
  if (!Number.isFinite(n) || n <= 0) return 0;      // 0 值 / 缺值 → 不上色
  
//符合阈值内 返回0，1，2，3
    for (let i = 0; i < GRID_LEVEL.length; i += 1) {
    if (n <= GRID_LEVEL[i]) return i + 1;
    }

//远超阈值 返回最后一个颜色 
  return GRID_RAMP.length;                          // 超过最后一档
}

export function gridStyle(feature) {
  const bucket = bucketOf(feature.get('total'));

  
  if (bucket === 0) return undefined;

  
  const style = new Style({
    fill: new Fill({ color: GRID_RAMP[bucket - 1] }),
    // 白细线：相邻格同为深色时不然会连成一片，看不出格网
    stroke: new Stroke({ color: 'rgba(255, 255, 255, 0.55)', width: 0.6 }),
  });
  
  return style;
}