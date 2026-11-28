package com.dawnivers.be.tiles;

/**
 * 一张瓦片的缓存键。
 *
 *  用 record：自动生成 equals / hashCode，Caffeine 靠它判重。
 *   手写类漏一个字段，症状是「命中率一直是 0」，而且代码看起来完全正确。
 *
 *  四个坐标字段 + 一个版本字符串，全部是值语义（int / enum / String），
 *   没有数组、没有可变对象 —— 这是能放心当 key 的前提。
 *
 *  version 进 key 的理由：改版本号 = 旧键全部不命中 = 缓存整体失效，
 *   不需要 invalidateAll()，也不需要在 ETL 脚本里调接口。
 */
public record TileKey(TileLayer layer, int z, int x, int y, String version) {
}