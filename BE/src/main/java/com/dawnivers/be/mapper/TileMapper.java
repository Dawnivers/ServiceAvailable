package com.dawnivers.be.mapper;

import org.apache.ibatis.annotations.Mapper;
import org.apache.ibatis.annotations.Param;

import com.dawnivers.be.dto.TileBlob;

/**
 * 矢量瓦片（MVT）数据访问。
 *
 * ★ 这个 Mapper 只有一条 SQL，也没有业务字段的映射 —— 和 PoiMapper 那种
 *   「15 列 → PoiDto」不同，这里返回的是一个**二进制大对象**，
 *   ORM 的「行 → 对象」映射能力一处都用不上。
 *   保留 Mapper 这一层的唯一理由是和项目其它接口保持同一套结构，
 *   而不是因为 MyBatis 在这里提供了什么便利。
 *
 */
@Mapper
public interface TileMapper {

    /**
     * 取一张 poi 图层的矢量瓦片。
     *
     * @param z 缩放级别
     * @param x 瓦片列号（0 .. 2^z-1）
     * @param y 瓦片行号（0 .. 2^z-1，y 向下）
     * @return 包着 MVT 字节的对象；该瓦片范围没有要素时 data 是**长度 0 的数组**
     */
    TileBlob selectPoiTile(@Param("z") int z,
                           @Param("x") int x,
                           @Param("y") int y);
}
