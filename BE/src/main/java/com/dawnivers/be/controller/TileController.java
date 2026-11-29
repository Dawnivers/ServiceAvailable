package com.dawnivers.be.controller;

import java.time.Duration;

import org.springframework.http.CacheControl;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import com.dawnivers.be.service.TileService;
import com.dawnivers.be.tiles.TileLayer;

/**
 * 矢量瓦片（MVT）接口。
 *
 * <pre>
 *   GET /api/tiles/poi/{z}/{x}/{y}.pbf
 *   例：GET /api/tiles/poi/12/3348/1682.pbf   → 53,869 字节的 protobuf
 * </pre>
 *
 * ★ 这是本项目第一个「返回二进制而不是 JSON」的接口，五个地方和别的接口不一样：
 *
 *   ① Content-Type 必须是 application/vnd.mapbox-vector-tile。
 *      OpenLayers 靠它决定用 MVT 解码；写成 application/octet-stream，
 *      浏览器会当文件下载，图层一片空白。
 *   ② 路径带 .pbf 后缀：这是瓦片生态的惯例，CDN / nginx 的缓存规则都按它配。
 *      {y:[0-9]+} 加了数字约束，避免 /abc.pbf 这种脏值进到 SQL。
 *   ③ 空瓦片返回 204 而不是 200 + 空 body：语义更准，且能让浏览器/代理
 *      明确缓存这个「这里没东西」的结论，避免反复重试。
 *   ④ Cache-Control 必须带：瓦片 URL 唯一决定内容（同一 z/x/y 永远同一结果），
 *      天然适合缓存。不设的话拖动地图会把同样的瓦片反复回源算一遍。
 *   ⑤ gzip 不在代码里做：交给 Spring 的 compression filter，
 *      前提是 application.properties 的 server.compression.mime-types
 *      里加上这个 MVT 类型（否则不压缩，143 KB 就实打实传 143 KB）。
 */
@RestController
@RequestMapping("/api/tiles")
public class TileController {

    /** MVT 的官方 MIME 类型（Mapbox Vector Tile 规范里定义的） */
    private static final String MVT_MEDIA_TYPE = "application/vnd.mapbox-vector-tile";

   

    /**
     * 一年 + immutable。
     *
     * ★ 敢给一年，前提是 URL 里带了版本号（?v=20261128）：
     *   同一个 URL 的内容永远不变，换数据就是换 URL —— 失效靠版本号，不靠 max-age。
     * ★ immutable 的实际作用：浏览器连「普通刷新时去问一下」都省了，直接吃缓存。
     *   没有版本号时千万别这么写，否则会变成「一年不动」的事故。
     * ★ 版本号是两处：BE 的 tiles.version（进 Caffeine 的 key）
     *   + FE 的 VITE_TILE_VERSION（进 URL）。两边一起改才真的全站失效。
     */
    private static final CacheControl CACHE = CacheControl.maxAge(Duration.ofDays(365))
            .cachePublic()
            .immutable();

    private final TileService tileService;

    public TileController(TileService tileService) {
        this.tileService = tileService;
    }

    /**
     * 取一张 poi 图层的瓦片。
     *
     * ★ produces 写了 MVT 类型：万一客户端显式要求 application/json，
     *   Spring 会直接 406，而不是先查库再把二进制当 JSON 发出去。
     */
    @GetMapping(value = "/{layer}/{z}/{x}/{y:[0-9]+}.pbf", produces = MVT_MEDIA_TYPE)
    public ResponseEntity<byte[]> poiTile(
                                          @PathVariable String layer,
                                          @PathVariable int z,
                                          @PathVariable int x,
                                          @PathVariable int y) {

        TileLayer t = TileLayer.fromPath(layer);
        byte[] tile = tileService.tile(t, z, x, y);

        if (tile.length == 0) {
        return ResponseEntity.noContent().cacheControl(CACHE).build();
                }

        return ResponseEntity.ok()
                
                .cacheControl(CACHE)
                .body(tile);
    }
}
