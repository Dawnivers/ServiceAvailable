package com.dawnivers.be.mapper;

import org.apache.ibatis.annotations.Mapper;
import org.apache.ibatis.annotations.Param;

import com.dawnivers.be.dto.TileBlob;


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
                           
    /** 格网（面）瓦片 */
    TileBlob selectGridTile(@Param("z") int z,
                            @Param("x") int x,
                            @Param("y") int y);
    
    /** 步行路网（线）瓦片 */
    TileBlob selectRoadTile(@Param("z") int z,
                            @Param("x") int x,
                            @Param("y") int y);    
}
