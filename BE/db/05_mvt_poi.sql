
ALTER TABLE poi
  ADD COLUMN IF NOT EXISTS geom_3857 geometry(Point, 3857)
  GENERATED ALWAYS AS (ST_Transform(geom, 3857)) STORED;



CREATE INDEX IF NOT EXISTS idx_poi_3857 ON poi USING GIST (geom_3857);

-- 新列刚生成时 planner 没有它的统计信息，不 ANALYZE 可能仍走全表扫。
ANALYZE poi;


-- ── ③ 瓦片函数 ─────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION poi_mvt(
  z integer,          -- 【契约】参数名必须是 z/x/y：pg_tileserv 靠名字自动发现函数
  x integer,
  y integer
)
RETURNS bytea         -- 【契约】MVT 就是二进制
AS $$
 
  WITH core AS (
    SELECT ST_TileEnvelope(z, x, y) AS g
  ),

  buf AS (
    SELECT ST_TileEnvelope(z, x, y, margin => (64.0 / 4096)::float8) AS g
  ),

 cell AS (
    SELECT 500 * power(2, GREATEST(0, 11 - z)) AS m
  ),
 sampled AS (
    SELECT gid, category, geom_3857 FROM (
      SELECT p.gid, p.category, p.geom_3857,
             row_number() OVER (
               PARTITION BY floor(ST_X(p.geom_3857) / (SELECT m FROM cell))::bigint,
                            floor(ST_Y(p.geom_3857) / (SELECT m FROM cell))::bigint
               ORDER BY p.gid
             ) AS rn
      FROM poi p, buf
      WHERE p.geom_3857 && buf.g
        AND z < 11
    ) s WHERE rn = 1
  ),
  -- 高 zoom：全量（和现在完全一样）
  -- ★ CTE 不能叫 full：FULL 是 SQL 关键字，PG 18 直接报
  --   syntax error at or near "full"（本地和服务器都试过）。
  --   这个名字换过一次就再也 apply 不上去，2026-11-29 部署到服务器时才暴露 ——
  --   本地库里的函数是更早一版（没有这个 CTE）建的，所以本地一直"看着正常"。
  dense AS (
    SELECT p.gid, p.category, p.geom_3857
    FROM poi p, buf
    WHERE p.geom_3857 && buf.g
      AND z >= 11
  ),
   mvt AS (
    SELECT ST_AsMVTGeom(x.geom_3857, core.g, 4096, 64, true) AS geom,
           x.gid, x.category
    FROM (SELECT * FROM dense UNION ALL SELECT * FROM sampled) x, core
  ),
 
 
 f AS (SELECT * FROM mvt WHERE geom IS NOT NULL ORDER BY gid)
  SELECT ST_AsMVT(f.*, 'poi') FROM f;
$$ LANGUAGE sql STABLE;
