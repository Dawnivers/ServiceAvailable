ALTER TABLE walk_ways
  ADD COLUMN IF NOT EXISTS geom_3857 geometry(LineString, 3857)
  GENERATED ALWAYS AS (ST_Transform(geom, 3857)) STORED;

CREATE INDEX IF NOT EXISTS idx_walk_ways_3857 ON walk_ways USING GIST (geom_3857);
ANALYZE walk_ways;


CREATE OR REPLACE FUNCTION road_mvt(z integer, x integer, y integer)
RETURNS bytea AS $$
  WITH core AS (SELECT ST_TileEnvelope(z, x, y) AS g),
  buf  AS (SELECT ST_TileEnvelope(z, x, y, margin => (64.0 / 4096)::float8) AS g),
  mvt AS (
    SELECT ST_AsMVTGeom(w.geom_3857, core.g, 4096, 64, true) AS geom,
           w.id
    FROM walk_ways w, core, buf
    WHERE w.geom_3857 && buf.g    
    AND (z >= 12 OR w.length_m >= 500)  --  低 zoom 只出主路：16,642 → 6,650 要素，452 → 197 KB     
  ),
  
  f AS (SELECT * FROM mvt WHERE geom IS NOT NULL ORDER BY id)


  SELECT ST_AsMVT(f.*, 'road') FROM f;
$$ LANGUAGE sql STABLE;