package com.dawnivers.be.config;

import java.time.Duration;

import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

import com.dawnivers.be.tiles.TileKey;
import com.github.benmanes.caffeine.cache.Cache;
import com.github.benmanes.caffeine.cache.Caffeine;

/**
 * 瓦片缓存（E2，2026-11-27）。
 *
 *  这里的 Cache 是 com.github.benmanes.caffeine.cache.Cache，
 *   不是 org.springframework.cache.Cache —— 两个同名接口都在 classpath 上，
 * 
 *   我们要的三件事（按字节称重、key 带版本、空数组也算命中）
 */
@Configuration
public class TileCacheConfig {

    /** 128 MB：约 1,400 张 z11 格网（92 KB）或 280 张 z12 路网（452 KB） */
    private static final long MAX_BYTES = 128L * 1024 * 1024;

    /**
     *  maximumWeight + weigher：按字节算容量。
     *   瓦片从 54 KB（poi z12）到 452 KB（road z12）不等，按「张数」设上限会让大瓦片吃光内存。
     *  expireAfterWrite(30min)：写入 30 分钟后必过期，与访问热度无关 ——
     *   保证「最旧的瓦片也不会太旧」，是版本号之外的第二道保险。
     *   
     *  recordStats()：命中率可观测。开销是几次 LongAdder 自增，可以忽略。
     *
     */
    @Bean
    public Cache<TileKey, byte[]> tileCache() {
        return Caffeine.newBuilder()
                .maximumWeight(MAX_BYTES) //最大容量
                .weigher((TileKey key, byte[] body) -> body.length) //按字节算容量
                .expireAfterWrite(Duration.ofMinutes(30)) //缓存时间
                .recordStats()
                .build();
    }
}