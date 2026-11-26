import Style from 'ol/style/Style.js';
import Icon from 'ol/style/Icon.js';



const CATEGORY_ICON = {
  school: '/icons/xuexiao.svg',
  hospital: '/icons/yiyuan.svg',
  mall: '/icons/shangchangtubiao-.svg',
  park: '/icons/gongyuan.svg',
};

// 将字典变成嵌套数组[['school', '/icons/xuexiao.svg'], ['hospital', '/icons/yiyuan.svg'], ...]
const PAIRS = Object.entries(CATEGORY_ICON);

// 把每个 [类别, 路径] 换成 [类别, Style]
const ENTRIES = PAIRS.map(([category, url]) => [
  category,
  new Style({
    image: new Icon({
      src:url,
      scale: 0.42,
      anchor: [0.5, 0.5],
      declutterMode: 'none',   //  坑 1 的修法，必须跟着搬进来
    }),
  }),
]);

//将嵌套数组变成字典{ school: Style, hospital: Style, mall: Style, park: Style }
const STYLES = Object.fromEntries(ENTRIES);

export function poiStyle(feature) {
 return STYLES[feature.get('category')];
}