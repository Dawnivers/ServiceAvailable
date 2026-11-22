-- ═══════════════════════════════════════════════════════════════════════════
--  05_mvt_poi.sql —— poi 图层的矢量瓦片（MVT）
--
--  做什么：给 poi 表加一列 3857 几何（生成列）+ GiST 索引 + 一个瓦片函数，
--          使 `SELECT poi_mvt(z, x, y)` 直接吐出一张 .pbf 的字节流。
--
--  何时跑：一次。三段全部幂等（IF NOT EXISTS / OR REPLACE），重复跑不报错。
--  耗时  ：加列重写 16,016 行（秒级）；建索引（毫秒级）；ANALYZE（毫秒级）。
--
--  验证（单独执行，不在本文件里）：
--    SELECT count(*) FROM poi WHERE geom_3857 IS NULL;             -- 期望 0
--    SELECT ST_SRID(geom_3857) FROM poi LIMIT 1;                   -- 期望 3857
--    SELECT count(*) FROM poi WHERE geom IS NOT NULL;              -- 期望 16016
--    SELECT octet_length(poi_mvt(12, 3348, 1682));                 -- 期望 53869
--    SELECT octet_length(poi_mvt(12, 3351, 1684));                 -- 期望 396（15 个点）
--    EXPLAIN (ANALYZE, BUFFERS) SELECT poi_mvt(12, 3348, 1682);    -- 看 Buffers: shared hit
--
--  可调点按 6 组标注；改任何一组前先读那一行上面的注释：
--    【契约·勿动】 参数名 / 返回类型 / STABLE —— 改了外部（URL、pg_tileserv）会错
--    【extent】    4096 出现 2 次：margin 分母 + ST_AsMVTGeom 第 3 参（必须同步改）
--    【buffer】    64   出现 2 次：margin 分子 + ST_AsMVTGeom 第 4 参（必须同步改）
--    【内容】      图层名 / 属性清单 / 数据源表 —— 改了前端可见字段和瓦片体积会跟着变
--    【策略】      WHERE 条件 / 收尾 CTE —— W2 的低 zoom 防御加在这两处
--    【表外】      geom_3857 生成列 + idx_poi_3857 —— 换表（如 grid_500m）时要照着补一套
-- ═══════════════════════════════════════════════════════════════════════════


-- ── ① 加列：3857 生成列 ────────────────────────────────────────────────────
-- 【表外】为什么用生成列，而不是在查询里 ST_Transform：
--   查询里转 → WHERE 的表达式不是索引条件 → 全表扫（实测读页 1,225 → 4,019）。
--   生成列把结果存下来 → `geom_3857 && 包络` 是纯数值比较 → GiST 用得上。
-- 注意：表达式一旦建好不能 ALTER，要改只能 DROP COLUMN 再重加（会重写整表）。
ALTER TABLE poi
  ADD COLUMN IF NOT EXISTS geom_3857 geometry(Point, 3857)
  GENERATED ALWAYS AS (ST_Transform(geom, 3857)) STORED;


-- ── ② 建索引 + 更新统计 ────────────────────────────────────────────────────
-- 【表外】GiST 是唯一能用 `&&`（包围盒相交）的索引类型，B-tree 对几何无效。
-- 16,016 行不必 CONCURRENTLY；换到 grid_500m（39,820 行）时再考虑。
CREATE INDEX IF NOT EXISTS idx_poi_3857 ON poi USING GIST (geom_3857);

-- 新列刚生成时 planner 没有它的统计信息，不 ANALYZE 可能仍走全表扫。
ANALYZE poi;


-- ── ③ 瓦片函数 ─────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION poi_mvt(
  z integer,          -- 【契约·勿动】参数名必须是 z/x/y：pg_tileserv 靠名字自动发现函数
  x integer,
  y integer
)
RETURNS bytea         -- 【契约·勿动】MVT 就是二进制
AS $$
  -- 【契约·勿动】core = 瓦片真实范围，是坐标换算的基准。
  -- 绝不能把外扩过的包络传给 ST_AsMVTGeom 当 bounds，否则整片内容朝中心缩放偏移 1.5%。
  WITH core AS (
    SELECT ST_TileEnvelope(z, x, y) AS g
  ),

  -- 【buffer ×1 / extent ×1】给 WHERE 用的外扩包络。
  -- margin 是「瓦片边长的比例」，必须 = buffer / extent：
  --   偏小 → 能画的范围里没有数据 → 瓦片接缝缺边
  --   偏大 → 多捞行再被裁掉 → 白干活（结果仍正确）
  -- 这个比例天生跟着 z 走：同样的 64 个单位，在 z8 是 2,445.98 m，在 z12 是 152.87 m。
  buf AS (
    SELECT ST_TileEnvelope(z, x, y, margin => (64.0 / 4096)::float8) AS g
  ),

  mvt AS (
    SELECT
      -- 【extent ×2】第 3 参 4096 = 瓦片坐标格数
      -- 【buffer ×2】第 4 参 64   = 允许越界的瓦片单位数
      -- 第 5 参 true = clip：把 [-64, 4160] 之外的几何裁掉，裁掉的行返回 NULL
      -- 精度 = 瓦片宽度 / extent：z12 时 9,783.94 / 4096 ≈ 2.39 m
      ST_AsMVTGeom(p.geom_3857, core.g, 4096, 64, true) AS geom,

      -- 【内容·最高性价比】只带点选和上色要用的两列。
      -- 实测同一张瓦片（2,321 要素）：
      --   只有 geom 25,350 B → +gid 48,410 → +category 53,869 → +name 143,153（5.6×）
      p.gid, p.category
    -- 【内容·数据源】换成 grid_500m 时，几何列要换成它的 3857 列（目前它只有 4326 的 geom）
    FROM poi p, core, buf
    -- 【策略·插入点】低 zoom 防御加在这里：按 z 过滤、降采样、类别白名单
    WHERE p.geom_3857 && buf.g
  ),

  -- 【策略·收尾】要素数上限加在这里，例如 ORDER BY ... LIMIT 3000
  -- IS NOT NULL 不能省：被裁掉的几何若不剔除会静默丢要素（实测 2,322 → 2,321）
  f AS (SELECT * FROM mvt WHERE geom IS NOT NULL ORDER BY gid)

  -- 【内容·图层名】'poi' 会写进瓦片；前端 style 里按 layerName 取要素，改名前端要跟
  SELECT ST_AsMVT(f.*, 'poi') FROM f;
$$ LANGUAGE sql STABLE;
-- 【契约·勿动】STABLE：不修改数据、但读表（所以不能写 IMMUTABLE），
--   写 VOLATILE 会让 planner 放弃优化，还会影响函数内查询的缓存行为。
