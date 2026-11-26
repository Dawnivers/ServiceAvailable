<script setup>
/**
 * 图层控制面板（两列对照版）—— 纯展示组件（presentational）
 *
 * 设计原则：
 *   1. 不 import 任何地图对象（OL / store），只认 props 与 emit
 *   2. 状态由父组件持有：父组件改 props → 这里自动重绘
 *   3. 用户操作只抛事件：toggle / opacity-change / option-pick
 *
 * ★ 布局仍然共用一个网格，背景却按列单独绘制：
 *   左列从顶部开始；MVT 列从第一个配对项开始，上方不画背景、也不拦地图操作。
 *   MVT 标题放在首项上方，因此可以裁掉右上留白，同时保留 POI、格网行对齐。
 *
 * 行配对规则：右列每一项用 `pair` 字段指名左列哪个 id 是它的「同一批数据」。
 *   poiMvt.pair = 'poi'   → POI 设施 ｜ POI 设施（MVT）
 *   gridMvt.pair = 'heat' → 可达性热力图 ｜ 格网（MVT）
 *   没有 pair 的（roadMvt）追加在最后，左列留空。
 *
 * columns[i].layers 每一项的形状：
 *   {
 *     id: string,            // 唯一标识，emit 时原样带回
 *     name: string,          // 显示名
 *     tag: string,           // 右侧小灰字（底图 / WMS / 16,016）
 *     visible: boolean,      // 勾选状态（由父组件持有，不要在子组件内部改）
 *     opacity: number|null,  // null = 不显示滑杆；0~1 = 显示滑杆
 *     chips: [{ label, count, color }]  // 可选：颜色小标签（只展示，不可点）
 *     options: [{ key, label }],        // 可选：可点的单选按钮（热力图类别）
 *     selected: string,                 // 可选：当前选中的 option key
 *     pair: string,                     // 可选：右列用它指向左列的 id
 *   }
 */
import { computed } from 'vue';

// ── 变量区：能调的 UI 常量集中放这里
const ACCENT = '#1565C0'; // 主色（与图层样式里的学校蓝一致）
const COL_W = 246; // 单列宽度

const props = defineProps({
  // [{ title, layers }]，当前按两列设计；模板按 columns.length 铺网格，多一列也能排
  columns: { type: Array, required: true },
  showCount: { type: Boolean, default: true },
  columnWidth: { type: Number, default: COL_W },
});

const emit = defineEmits(['toggle', 'opacity-change', 'option-pick']);

/** 勾选框：只上报"我想要什么"，不在这里改数据 */
function onToggle(layer) {
  emit('toggle', layer.id, !layer.visible);
}

/** 类别单选（热力图）：点已选中的那个不做任何事，避免白重发一次 GetMap */
function onOption(layer, key) {
  if (layer.selected === key) return;
  emit('option-pick', layer.id, key);
}

/** 透明度滑杆：input 事件 = 拖动中连续触发（实时预览） */
function onOpacity(layer, event) {
  emit('opacity-change', layer.id, Number(event.target.value));
}

/** 每层右侧的小灰字：优先用 layer.tag，没有就空着 */
function tagOf(layer) {
  return layer.tag ?? '';
}

/** 滑杆填充比例（0~1），给 CSS 画蓝色进度条用 */
function ratio(layer) {
  if (layer.opacity == null) return 0;
  return Math.max(0, Math.min(1, layer.opacity));
}

/**
 * 把 N 列拍平成「行 × 列」的矩阵。
 *
 * ★ 以第一列为基准逐行配对，右列靠 pair 认领；认领不到的追加在后面。
 *   这样左列的自然顺序（底图 → 注记 → 区划 → POI → 热力图）不会被配对规则打乱。
 */
const rows = computed(() => {
  const [first = { layers: [] }, ...rest] = props.columns;
  const claimed = new Set();
  const out = [];

  for (const layer of first.layers) {
    const cells = [layer];

    for (const col of rest) {
      const mate = col.layers.find((m) => m.pair === layer.id) ?? null;
      if (mate) claimed.add(mate.id);
      cells.push(mate);
    }

    out.push({ key: layer.id, cells });
  }

  // 没被认领的项（例如路网没有 WMS 对应物）单独占一行，靠列号贴到自己的列
  props.columns.forEach((col, ci) => {
    if (ci === 0) return;
    for (const layer of col.layers) {
      if (claimed.has(layer.id)) continue;
      const cells = new Array(props.columns.length).fill(null);
      cells[ci] = layer;
      out.push({ key: layer.id, cells });
    }
  });

  return out;
});

/** 网格第 1 行是左标题，数据行从第 2 行开始。按内容定位，不写死像素偏移。 */
const columnLayout = computed(() => props.columns.map((col, ci) => {
  const firstIndex = rows.value.findIndex((row) => row.cells[ci] != null);
  const firstDataRow = firstIndex < 0 ? 2 : firstIndex + 2;
  return {
    firstDataRow,
    headerRow: ci === 0 ? 1 : Math.max(1, firstDataRow - 1),
    surfaceRow: `${ci === 0 ? 1 : firstDataRow} / ${rows.value.length + 2}`,
  };
}));

const gridStyle = computed(() => ({
  gridTemplateColumns: `repeat(${props.columns.length}, ${props.columnWidth}px)`,
}));
</script>

<template>
  <div class="layer-panel" :style="{ width: columns.length * columnWidth + 'px' }">
    <!-- 一个网格装下「表头 + 所有行 × 所有列」，行高由网格统一分配 -->
    <div class="lp-grid" :style="gridStyle">
      <!-- 背景与内容分离：右列只从 POI 行向下铺卡片，上方留给地图。 -->
      <div
        v-for="(col, ci) in columns"
        :key="'surface-' + ci"
        class="lp-surface"
        :class="{ 'is-lowered': ci > 0 }"
        :style="{ gridColumn: String(ci + 1), gridRow: columnLayout[ci].surfaceRow }"
        aria-hidden="true"
      />

      <!-- 右列标题贴在第一项上方，底边与第一项的顶边相接。 -->
      <div
        v-for="(col, ci) in columns"
        :key="'head-' + ci"
        class="lp-cell lp-cell--head"
        :class="ci === 0 ? 'is-first' : 'is-other'"
        :style="{ gridColumn: String(ci + 1), gridRow: String(columnLayout[ci].headerRow) }"
      >
        <span class="lp-title">{{ col.title }}</span>
        <span v-if="showCount" class="lp-count">{{ col.layers.length }} 个图层</span>
      </div>

      <!-- 数据行：每行是「左格 + 右格」，同一网格行 → 顶边和高度天然一致 -->
      <template v-for="(row, ri) in rows" :key="row.key">
        <div
          v-for="(cell, ci) in row.cells"
          :key="ci"
          class="lp-cell"
          :class="[ci === 0 ? 'is-first' : 'is-other', {
            'is-empty': !cell,
            'is-off': cell && !cell.visible,
            'is-before': ri + 2 < columnLayout[ci].firstDataRow,
          }]"
          :style="{ gridColumn: String(ci + 1), gridRow: String(ri + 2) }"
        >
          <template v-if="cell">
            <!-- 勾选 + 名称 -->
            <label class="lp-row">
              <input
                class="lp-cb-input"
                type="checkbox"
                :checked="cell.visible"
                @change="onToggle(cell)"
              />
              <span class="lp-cb" :aria-hidden="true">
                <svg viewBox="0 0 12 12" width="10" height="10">
                  <path
                    d="M1.5 6.2 4.4 9 10.5 2.6"
                    fill="none"
                    stroke="#fff"
                    stroke-width="2"
                    stroke-linecap="round"
                    stroke-linejoin="round"
                  />
                </svg>
              </span>
              <span class="lp-name">{{ cell.name }}</span>
              <span class="lp-tag">{{ tagOf(cell) }}</span>
            </label>

            <!-- 透明度（opacity 为 null 时整块不渲染） -->
            <div v-if="cell.opacity != null" class="lp-op">
              <input
                class="lp-range"
                type="range"
                min="0"
                max="1"
                step="0.05"
                :value="cell.opacity"
                :style="{ '--fill': ratio(cell) * 100 + '%', '--accent': ACCENT }"
                :aria-label="cell.name + ' 透明度'"
                @input="onOpacity(cell, $event)"
              />
              <span class="lp-val">{{ cell.opacity.toFixed(1) }}</span>
            </div>

            <!-- 类别小标签（可选） -->
            <div v-if="cell.chips && cell.chips.length" class="lp-chips">
              <span
                v-for="c in cell.chips"
                :key="c.label"
                class="lp-chip"
                :style="{ background: c.color }"
              >
                {{ c.label }} {{ c.count.toLocaleString() }}
              </span>
            </div>

            <!-- 可点的类别单选（热力图）：只在图层开启时出现，
                 关着的时候显示一排按钮反而让人以为已经生效了 -->
            <div v-if="cell.options && cell.options.length && cell.visible" class="lp-options">
              <button
                v-for="o in cell.options"
                :key="o.key"
                type="button"
                class="lp-opt"
                :class="{ 'is-on': o.key === cell.selected }"
                @click.stop="onOption(cell, o.key)"
              >
                {{ o.label }}
              </button>
            </div>
          </template>
        </div>
      </template>
    </div>
  </div>
</template>

<style scoped>
.layer-panel {
  position: absolute;
  left: 16px;
  top: 76px;
  z-index: 15;
  font-family: 'Microsoft YaHei', 'Segoe UI', sans-serif;
  color: #2b4359;
  user-select: none;
  /* 外框不画背景、不拦事件，右上留白可以直接拖动和缩放地图。 */
  pointer-events: none;
}

.lp-grid {
  display: grid;
  isolation: isolate;
}

/* 装饰背景不参与内容行高，也不接收鼠标事件。 */
.lp-surface {
  min-width: 0;
  min-height: 0;
  z-index: 0;
  background: rgba(255, 255, 255, 0.95);
  border: 1px solid #dde5ec;
  border-radius: 12px;
  box-shadow: 0 6px 20px rgba(16, 42, 67, 0.12);
  backdrop-filter: blur(6px);
  pointer-events: none;
}
.lp-surface.is-lowered {
  border-top: none;
  border-radius: 0 0 12px 12px;
}

.lp-cell {
  position: relative;
  z-index: 1;
  min-width: 0;
  padding: 8px 14px;
  border-top: 1px solid #f0f4f8;
  align-self: stretch;
  pointer-events: auto;
}
.lp-cell--head {
  padding: 12px 14px 8px;
  border-top: none;
  display: flex;
  align-items: center;
  justify-content: space-between;
}
.lp-cell--head.is-other {
  /* 标题取自然高度并贴在上一行底部，不把整行染成白色。 */
  align-self: end;
  background: rgba(255, 255, 255, 0.95);
  border: 1px solid #dde5ec;
  border-bottom: none;
  border-radius: 12px 12px 0 0;
  backdrop-filter: blur(6px);
}
.lp-cell.is-empty {
  pointer-events: none;
}
/* 首项之前的占位格不绘制、不撑大左侧底图行，也不阻挡地图。 */
.lp-cell.is-before {
  visibility: hidden;
  min-height: 0;
  padding: 0;
  border: none;
  pointer-events: none;
}

.lp-title {
  font-size: 13px;
  font-weight: 700;
  color: #17334d;
}
.lp-count {
  font-size: 11px;
  color: #8aa0b4;
}

/* 关闭态：整行变淡，但勾选框仍可点 */
.lp-cell.is-off .lp-name {
  color: #9aaec1;
}

.lp-row {
  display: flex;
  align-items: center;
  gap: 9px;
  cursor: pointer;
  font-size: 12.5px;
}

/* 原生 checkbox 藏起来但保留可访问性（键盘 Tab / 空格） */
.lp-cb-input {
  position: absolute;
  opacity: 0;
  width: 0;
  height: 0;
}
.lp-cb {
  width: 15px;
  height: 15px;
  flex: none;
  border-radius: 4px;
  border: 1.5px solid #b7c7d6;
  background: #fff;
  display: flex;
  align-items: center;
  justify-content: center;
  transition: background 0.12s, border-color 0.12s;
}
.lp-cb svg {
  opacity: 0;
  transition: opacity 0.12s;
}
.lp-cb-input:checked + .lp-cb {
  background: #1565c0;
  border-color: #1565c0;
}
.lp-cb-input:checked + .lp-cb svg {
  opacity: 1;
}
.lp-cb-input:focus-visible + .lp-cb {
  outline: 2px solid rgba(21, 101, 192, 0.5);
  outline-offset: 2px;
}

.lp-name {
  flex: 1;
  color: #2b4359;
  white-space: nowrap;
}
.lp-tag {
  font-size: 10.5px;
  color: #9aaec1;
  flex: none;
}

/* ── 透明度滑杆 ─────────────────────────── */
.lp-op {
  display: flex;
  align-items: center;
  gap: 8px;
  margin: 8px 0 2px 24px; /* 左边距 = 勾选框宽度 + 间距，和文字对齐 */
}
.lp-range {
  flex: 1;
  -webkit-appearance: none;
  appearance: none;
  height: 3px;
  border-radius: 2px;
  outline: none;
  cursor: pointer;
  /* 用 CSS 变量画"已填充"部分，跨浏览器稳定 */
  background: linear-gradient(
    to right,
    var(--accent) 0%,
    var(--accent) var(--fill),
    #e3eaf2 var(--fill),
    #e3eaf2 100%
  );
}
.lp-range::-webkit-slider-thumb {
  -webkit-appearance: none;
  width: 11px;
  height: 11px;
  border-radius: 50%;
  background: #fff;
  border: 2px solid var(--accent);
  box-shadow: 0 1px 2px rgba(0, 0, 0, 0.15);
  cursor: grab;
}
.lp-range::-moz-range-thumb {
  width: 11px;
  height: 11px;
  border-radius: 50%;
  background: #fff;
  border: 2px solid var(--accent);
  cursor: grab;
}
.lp-val {
  width: 22px;
  text-align: right;
  font-size: 10.5px;
  color: #8aa0b4;
  font-variant-numeric: tabular-nums;
}

/* ── 类别小标签 ─────────────────────────── */
.lp-chips {
  display: flex;
  flex-wrap: wrap;
  gap: 6px;
  margin: 8px 0 2px 24px;
}
.lp-chip {
  font-size: 10.5px;
  line-height: 1.5;
  padding: 2px 8px;
  border-radius: 10px;
  color: #fff;
  white-space: nowrap;
}

/* ── 类别单选（热力图）──────────────────── */
.lp-options {
  display: flex;
  flex-wrap: wrap;
  gap: 4px;
  margin: 8px 0 2px 24px; /* 和 chips 对齐 */
}
.lp-opt {
  font-size: 10.5px;
  line-height: 1.5;
  padding: 2px 8px;
  border-radius: 10px;
  border: 1px solid #dde5ec;
  background: #fff;
  color: #5b7286;
  font-family: inherit;
  cursor: pointer;
  white-space: nowrap;
  transition: background 0.12s, border-color 0.12s, color 0.12s;
}
.lp-opt:hover {
  border-color: #b7c7d6;
  background: #f7fafd;
}
/* 选中态：实心蓝，和勾选框用同一个主色 */
.lp-opt.is-on {
  border-color: #1565c0;
  background: #1565c0;
  color: #fff;
}
</style>
