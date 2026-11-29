-- ═══════════════════════════════════════════════════════════════════════════
--  06_mvt_grid.sql —— grid_500m 的面矢量瓦片
--
--  与 05_mvt_poi.sql 的结构完全一致，只差三处（面 vs 点）：
--    ① 几何类型是 Polygon（生成列的 typmod 必须写对）
--    ② 属性里带 r_*（卡片要倍数，实测 +24 KB；centroid 另算，不进瓦片）
--    ③ 有 z 门控：z < 8 直接空瓦片（BE 转 204）。前端配套 view minZoom=8 / 瓦片 minZoom=8。
--       挡掉的是 z7 —— 单张 2,020,894 B / 2,159 ms（2026-11-28 实测，武汉中心瓦片）。
--       留着它只为一件事：让人缩到全市时等两秒看一张糊成一片的图，不值得。
--       ★ 两处是同一个阈值：瓦片 z8 ↔ 视图 z9；而 OL 的图层 minZoom 是排他的
--         （`zoom > minZoom` 才可见），所以前端写 8 才是"从 z9 起显示"。改一个必须改另一个。
--
--  实测（2026-11-24，武汉中心所在瓦片）：
--    z10  5,355 格 / 276,803 B     z11  1,400 格 / 81,792 B
--    z12    378 格 /  25,092 B
-- ═══════════════════════════════════════════════════════════════════════════

-- ── ① 3857 生成列（照 05 的【表外】补一套）──────────────────────────────
ALTER TABLE grid_500m
  ADD COLUMN IF NOT EXISTS geom_3857 geometry(Polygon, 3857)
  GENERATED ALWAYS AS (ST_Transform(geom, 3857)) STORED;

-- ── ② GiST + 统计 ────────────────────────────────────────────────────────
CREATE INDEX IF NOT EXISTS idx_grid_500m_3857 ON grid_500m USING GIST (geom_3857);
ANALYZE grid_500m;

-- ── ③ 瓦片函数 ───────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION grid_mvt(z integer, x integer, y integer)
RETURNS bytea AS $$
  WITH core AS (SELECT ST_TileEnvelope(z, x, y) AS g),
  buf  AS (SELECT ST_TileEnvelope(z, x, y, margin => (64.0 / 4096)::float8) AS g),
  mvt AS (
    SELECT
      ST_AsMVTGeom(g.geom_3857, core.g, 4096, 64, true) AS geom,
      -- 【内容·属性预算】11 列：6 个计数 + 5 个倍数。
      --   r_* 是 numeric(8,2)，MVT 里按 double 编码；实测 62 KB → 82 KB（z11）。
      --   为什么值得：前端卡片直接用，点选从此 0 请求。
      --   为什么没有 centroid：文本坐标是 +56 KB，而多边形顶点已经在瓦片里，
      --   前端求个顶点质心就够了（10 m 级精度，卡片只显示到 4 位小数）。
      g.gid, g.total, g.school, g.hospital, g.mall, g.park,
      g.r_total, g.r_school, g.r_hospital, g.r_mall, g.r_park
    FROM grid_500m g, core, buf
    -- 【策略·门控】z < 8 不出数据：低 zoom 一张瓦片 2 MB，收益远小于代价。
    --   注意它在 WHERE 里而不是 RETURN 里短路 —— 这样空瓦片就是一个"零行的聚合"，
    --   ST_AsMVT 对零行返回空 bytea，BE 的 length==0 分支照旧转 204。
    WHERE z >= 8 AND g.geom_3857 && buf.g
     
  ),
  -- 【策略·收尾】被裁掉的行必须剔除，否则静默丢要素（同 05 坑）
  f AS (SELECT * FROM mvt WHERE geom IS NOT NULL ORDER BY gid)

  -- 【内容·图层名】前端 MVT({ layers: ['grid'] }) 必须与此一致
  SELECT ST_AsMVT(f.*, 'grid') FROM f;
$$ LANGUAGE sql STABLE;