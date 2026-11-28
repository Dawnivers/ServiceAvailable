package com.dawnivers.be.service;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.web.server.ResponseStatusException;

import com.dawnivers.be.dto.TileBlob;
import com.dawnivers.be.mapper.TileMapper;
import com.dawnivers.be.tiles.TileKey;
import com.dawnivers.be.tiles.TileLayer;


import com.github.benmanes.caffeine.cache.Cache;

@Service
public class TileService {

    /**
     * XYZ 方案的 zoom 上限。
     * 22 是业界约定：再往上 3857 的双精度已经撑不住「一个像素」的精度了。
     */
    public static final int MAX_ZOOM = 22;

    private final TileMapper tileMapper;

     /**  瓦片缓存，由 TileCacheConfig 提供的单例 Bean */
    private final Cache<TileKey, byte[]> cache;

    /**  缓存版本位，必须与 FE/.env 的 VITE_TILE_VERSION 同值 */
    private final String version;

     public TileService(TileMapper tileMapper,
                       Cache<TileKey, byte[]> cache,
                       @Value("${tiles.version:dev}") String version) {
        this.tileMapper = tileMapper;
        this.cache = cache;
        this.version = version;
    }

    /**
     * 取一张 poi 图层的瓦片。
     *
     * @return MVT 字节；**空瓦片返回长度 0 的数组**（不是 null），由 controller 决定返 204
     * @throws ResponseStatusException 400，z/x/y 越界时
     */
    public byte[] tile(TileLayer layer,int z, int x, int y) {
        validate(z, x, y); //合法性检查
        
        TileKey key = new TileKey(layer, z, x, y, version);
        
        
        return cache.get(key, this::load);
    }

     private byte[] load(TileKey k) {
        TileBlob blob = switch (k.layer()) {
            case POI  -> tileMapper.selectPoiTile(k.z(), k.x(), k.y());
            case GRID -> tileMapper.selectGridTile(k.z(), k.x(), k.y());
            case ROAD -> tileMapper.selectRoadTile(k.z(), k.x(), k.y());
        };

        // 三层都可能为空，逐层兜住：
        //   blob == null        → 理论上不会（SQL 一定返回一行），防御性
        //   blob.data() == null → 同样防御
        //   data.length == 0    → 正常情况：这一格没有要素
        if (blob == null || blob.data() == null) {
            return new byte[0];
        }
        return blob.data();
    }
    /**
     * 三个整数必须落在合法范围内。
     *
     *  不校验的后果很具体：用户手敲 /api/tiles/poi/99/1/1.pbf，
     *   ST_TileEnvelope(99,1,1) 会算出一个荒谬的包络，
     *   轻则空瓦片，重则 SQL 报错 500 —— 而这本来该是 400。
     */
    private void validate(int z, int x, int y) {
        if (z < 0 || z > MAX_ZOOM) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST,
                    "z must be in [0, " + MAX_ZOOM + "], got " + z);
        }

        // z <= 22 时 (1 << z) 最大 4,194,304，int 安全；
        // 如果哪天把 MAX_ZOOM 放开到 31 以上，这里会溢出，必须换 long。
        final int maxIndex = (1 << z) - 1;

        if (x < 0 || x > maxIndex) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST,
                    "x must be in [0, " + maxIndex + "] at z=" + z + ", got " + x);
        }
        if (y < 0 || y > maxIndex) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST,
                    "y must be in [0, " + maxIndex + "] at z=" + z + ", got " + y);
        }
    }
}
