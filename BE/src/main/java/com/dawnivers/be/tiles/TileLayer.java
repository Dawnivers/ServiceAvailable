package com.dawnivers.be.tiles;

import org.springframework.http.HttpStatus;
import org.springframework.web.server.ResponseStatusException;

/**
 * 瓦片图层白名单。
 *
 * ★ 为什么用枚举而不是「字符串直接拼 SQL」：
 *   /api/tiles/{layer}/... 里的 layer 是**用户输入**，而 SQL 的函数名
 *   （grid_mvt / road_mvt）是**标识符**，`#{}` 绑定不了、`${}` 拼就是注入口。
 *   枚举把「用户能说什么」收成一个有限集合，Service 再按枚举分派到固定的 mapper 方法。
 *
 * ★ 加一层只改两处：这里加一个常量 + TileMapper.xml 加一条 select。
 */
public enum TileLayer {

    POI("poi"),
    GRID("grid"),
    ROAD("road");

    private final String path;

    TileLayer(String path) {
        this.path = path;
    }

    

    /** 路径段 → 枚举；未知图层直接 404，不要落到 SQL 上再报 500 */
    public static TileLayer fromPath(String p) {
        for (TileLayer t : values()) {
            if (t.path.equals(p)) {
                return t;
            }
        }
        throw new ResponseStatusException(HttpStatus.NOT_FOUND, "unknown tile layer: " + p);
    }
}