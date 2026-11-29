# 部署说明（Docker + 宝塔面板）

> 线上地址：**https://project4.dawnivers.top**
> 服务器：腾讯云 2 核 / 3.6GB 内存 / 58GB 磁盘（CentOS Stream 9），宝塔面板 v12

---

## 一、线上是什么样

```
                   浏览器
                     │  https://project4.dawnivers.top  (443, Let's Encrypt, 自动续签)
                     ▼
          ┌──────────────────────────┐
          │  宝塔 nginx（宿主机）      │  已有 5 个站点共用这个 nginx
          │  反代 → 127.0.0.1:8088    │
          └────────────┬─────────────┘
                       ▼
          ┌──────────────────────────┐
          │  sa_web（nginx 容器）      │
          │   /            → dist     │
          │   /api/        ──┐        │
          │   /geoserver/  ──┼─┐      │
          └──────────────────┼─┼──────┘
                             │ │
                ┌────────────┘ └────────────┐
                ▼                           ▼
      ┌──────────────────┐        ┌──────────────────────┐
      │ sa_backend :8094 │        │ sa_geoserver :8080   │
      │ Spring Boot 3.5  │        │ 2.28.5 + 数据目录      │
      └────────┬─────────┘        └───────────┬──────────┘
               └──────────────┬───────────────┘
                              ▼
                 ┌──────────────────────────────┐
                 │ sa_db :5432                   │
                 │ PG18 + PostGIS3.6 + pgRouting │
                 └──────────────────────────────┘
```

| 容器 | 镜像 | 端口 | 实际内存 |
|---|---|---|---|
| sa_db | `pgrouting/pgrouting:18-3.6-4.0.1` | 不对外 | 165 MB |
| sa_geoserver | `sa-geoserver`（本地官方发行版自建） | `127.0.0.1:18080` | 418 MB |
| sa_backend | `sa-backend` | 不对外 | 176 MB |
| sa_web | `sa-web` | `127.0.0.1:8088` | 3 MB |

**只有 8088 一个端口对外（还只绑回环），其余全部走内部网络 `sa_net`。**
宿主机 5432 被宝塔自己的 PostgreSQL 占着、8080 也可能冲突，这样排布一个都不碰。

---

## 二、文件职责

| 文件 | 干什么 | 什么时候改 |
|---|---|---|
| `docker-compose.yml` | 四个服务、内存上限、健康检查、卷 | 加服务、调内存 |
| `.env` | 数据库口令、GeoServer 口令、端口（**不进 git，权限 600**） | 换口令 |
| `.env.example` | 上面那个的模板 | 新增配置项 |
| `Dockerfile.backend` | JRE + 本地编好的 jar（**默认走这条**） | 换 JDK |
| `Dockerfile.backend.src` | maven 从源码编译（可复现构建，备用） | 换机器/CI 时 |
| `Dockerfile.frontend` | nginx + 本地 build 出来的 dist（**默认**） | — |
| `Dockerfile.frontend.src` | node 从源码构建 + build arg 传 tk（备用） | 换机器/CI 时 |
| `Dockerfile.geoserver` | temurin + 官方 2.28.5 Jetty 发行版 + 中文字体 | 升级 GeoServer |
| `fonts/99-cjk-alias.conf` | 把 SLD 里的 `Microsoft YaHei` 映射到镜像里的文泉驿（不改 SLD 也能出汉字） | 换字体时 |
| `nginx.conf` | web 容器里的站点配置（静态 + 两条反代 + 关掉管理界面） | 加前缀、调超时 |
| `geoserver_data/` | GeoServer 数据目录：wuhan 工作区 + 9 个 SLD + **`www/icons/` 图标** + **加密密钥库** | 发布新图层/换图标 |
| `tools/build-geoserver-data.ps1` | 从本地 `D:\geoserver\data_dir` 重新裁出上面这个目录（含自检） | 数据目录要重新生成时 |
| `geoserver-dist/` | GeoServer 官方二进制发行版（124MB，镜像的来源） | 升级 GeoServer |
| `geodata/Spatial.dump` | 数据库快照 51.5MB（本地 `pg_dump -Fc`） | 数据更新时 |
| `artifacts/` | 本地构建产物 `be.jar` + `dist/` | 每次发版自动生成 |
| `init/10-restore-dump.sh` | 数据卷第一次创建时自动灌 dump | 换数据源 |
| `deploy.sh` | 服务器端运维入口 | 加运维动作 |
| `push.ps1` | **本地一键发版**（编译 → 上传 → 重建 → 自检） | — |
| `maven-settings.xml` | 阿里云 Maven 镜像（只在 .src 构建时用） | 换源 |

---

## 三、几个绕不开的「为什么」

### ① 为什么镜像里的 jar 和 dist 是本地编好传上去的？

这台服务器**出口带宽只有 ~0.5MB/s**（国内云小机器的典型限速），而本机上传有 2.2MB/s。
在服务器上跑多阶段构建要额外拉 `maven`（500MB）+ `node`（200MB）镜像，再联网拉全套依赖，
光等待就 40 分钟起；本地 Maven 仓库是热的、`node_modules` 也在，编一次 4 秒 + 0.3 秒。

所以默认用「产物型」Dockerfile。想彻底可复现（换台网络好的机器、或交给 CI），
把 compose 里的 `dockerfile:` 换成 `*.src` 即可，`deploy.sh build` 会从源码构建。

### ② 为什么 GeoServer 不用 `docker.osgeo.org/geoserver:2.28.5` 官方镜像？

同上：这台机器到 docker.osgeo.org 直连只有 ~68KB/s，拉 700MB 要三小时；
搭反向隧道中转也只到 680KB/s。

而本地 `D:\geoserver` 本来就是**官方 `geoserver-2.28.5-bin.zip` 解出来的 Jetty 发行版**
（纯 Java，跨平台）。把它打成 124MB 的包传上来只要 50 秒，版本和数据目录还 100% 对齐。

> 换个网络好的环境想改回官方镜像：compose 里删掉 `build:`，改回
> `image: docker.osgeo.org/geoserver:2.28.5`，数据目录挂载方式完全一样。

### ③ 为什么 `security/geoserver.jceks` 一个字节都不能动？

GeoServer 把数据源密码加密成 `crypt1:xxx` 存在
`geoserver_data/workspaces/wuhan/spatial_db/datastore.xml`，
解密密钥就在这个密钥库里。丢了它 → 密码解不开 → 所有图层 500。

也因此**数据库口令不能随手改**：改了库口令，GeoServer 里那个加密值就失效了。
解决办法是 `deploy.sh gs-fix` —— 走 GeoServer 的 REST 接口把新口令写回去，
GeoServer 收到明文后自己重新加密存盘。这一步在 `up` 里自动执行。

### ④ 为什么本地那 27MB 数据目录只搬了 0.4MB？（以及灰方块的教训）

原目录里 18MB 是日志、6MB 是 demo 数据、还有 cite/sf/tiger 等 8 个示例工作区。
真正在用的只有 `wuhan` 工作区（3 图层 + 9 SLD）+ `security/` + 几个全局配置 + `www/icons/`。

> **踩过的坑（2026-11-04）**：第一次裁剪时把 `www/`（0.47MB）当成 demo 数据排除了，
> 结果地图上 POI 图标全变成**灰色方块**。
> 因为 `poi_icons.sld` 用的是 ExternalGraphic：
> ```xml
> <sld:OnlineResource xlink:href="http://localhost:8080/geoserver/www/icons/school.svg?v=4"/>
> ```
> `/geoserver/www/...` 对应的就是这个 `www/` 文件夹。文件不在 → GeoServer 画不出图 →
> **退化成灰色占位方块**（不是报错，所以很容易以为是 SLD 丢了）。
>
> 顺带一提，`poi_icons.sld` 按比例尺分两档，所以「缩小看是小圆点」是**设计如此**：
> | 规则 | 比例尺 | 画什么 |
> |---|---|---|
> | `overview` | 分母 > 50000 | 3px 小圆点 |
> | 学校/医院/商场/公园 | 分母 ≤ 50000 | 36px 图标 |
> | 名称标签 | 分母 ≤ 12000 | 文字 |
>
> 重新生成数据目录一律用 `pwsh deploy\tools\build-geoserver-data.ps1`，
> 它会逐项自检（包括图标文件在不在），别手搓。

### ④-b 为什么镜像里要装中文字体？

`poi_icons.sld` 的标签写的是 `font-family: Microsoft YaHei`（Windows 字体）。
`eclipse-temurin:17-jre` 基础镜像里只有 DejaVu，**一个中文字都没有**，
JVM 找不到字形就把每个汉字画成一个方框 → 地图上全是 `□□□`。

```dockerfile
# Dockerfile.geoserver 里这一步
RUN apt-get update && apt-get install -y --no-install-recommends \
        fontconfig fonts-wqy-zenhei && fc-cache -f
COPY deploy/fonts/99-cjk-alias.conf /etc/fonts/conf.d/99-cjk-alias.conf
```

不改 SLD 的原因：本地 Windows 开发环境继续用雅黑，服务器用文泉驿，
**同一份 SLD 两边都能出中文**（`99-cjk-alias.conf` 负责把
`Microsoft YaHei` / `SimHei` / `宋体` 这些名字都映射到文泉驿）。

验证：`docker exec sa_geoserver fc-list :lang=zh` 应有 3 条，
`fc-match "Microsoft YaHei"` 应返回 `wqy-zenhei.ttc`。镜像因此从 677MB 涨到 705MB，值得。

### ⑤ 为什么数据库要挂 `/var/lib/postgresql` 而不是 `.../data`？

PG 18 的官方镜像把 `PGDATA` 改成了 `/var/lib/postgresql/18/docker`。
挂错位置数据会落在容器可写层，**容器一重建数据库就没了**。
这个坑在 `docker image inspect pgrouting/pgrouting:18-3.6-4.0.1` 里能看到。

### ⑥ 为什么健康检查要 `pg_isready -h 127.0.0.1`？

镜像初始化时会先起一个**只监听 unix socket、不监听 TCP** 的临时 server 来跑
`docker-entrypoint-initdb.d` 里的脚本（我们的 pg_restore 就在这儿）。
用默认的 socket 检查会在灌数据还没跑完时就报 healthy，害得 backend/geoserver 提前启动、连不上库。

### ⑦ 为什么 nginx 里挡掉 `/geoserver/web` 和 `/geoserver/rest`？

管理界面挂公网就是送暴力破解入口；而部署脚本自己需要 REST，
所以 GeoServer 单独绑了一个 `127.0.0.1:18080` 给本机脚本用。
想在浏览器里管理 GeoServer：

```bash
ssh -L 18080:127.0.0.1:18080 root@101.43.119.248
# 然后本地开 http://127.0.0.1:18080/geoserver/web/
```

管理员账号 `admin`，口令在服务器 `.env` 的 `GEOSERVER_ADMIN_PASSWORD`
（首次部署已从出厂默认的 `geoserver` 换掉）。

---

## 四、首次部署（从零开始）

```bash
# 1. 服务器上把代码和数据放好
mkdir -p /www/wwwroot/serviceAnalysis
tar -xzf deploy.tgz -C /www/wwwroot/serviceAnalysis

# 2. 配置
cd /www/wwwroot/serviceAnalysis/deploy
cp .env.example .env && vi .env      # 填 32 位数据库口令 + 24 位 GeoServer 口令
chmod 600 .env

# 3. 给这个 swap（**必做**：机器原本没 swap，3.6GB 内存跑四个 JVM/PG 会被 OOM kill）
fallocate -l 4G /swapfile && chmod 600 /swapfile
mkswap /swapfile && swapon /swapfile
echo '/swapfile none swap sw 0 0' >> /etc/fstab

# 4. 构建 + 启动（首次会自动灌 51MB dump）
./deploy.sh build
./deploy.sh up

# 5. 自检
./deploy.sh check
```

宝塔侧（已配好，重建环境时照做）：

```
网站 → 添加站点 → project4.dawnivers.top（纯静态，不建 FTP/数据库）
  → 反向代理 → 目标 http://127.0.0.1:8088，发送域名 $host
  → SSL → Let's Encrypt → 申请 → 部署
```

> **强制 HTTPS 有个坑**：宝塔 v12 把 `listen 80` 和 `listen 443 ssl` 写在**同一个
> server 块**里，所以跳转必须按 `$scheme` 判断，否则 HTTPS 会 301 到自己、无限循环。
> 当前配置（在 vhost 里 `#FORCE-HTTPS` 标记之间）：
> ```nginx
> set $hx 0;
> if ($scheme = http) { set $hx 1; }
> if ($request_uri ~ ^/\.well-known/) { set $hx 0; }   # 放行 ACME，否则续签失败
> if ($hx = 1) { return 301 https://$host$request_uri; }
> ```

---

## 五、日常：改完代码怎么上线

```powershell
# 本地（Windows）
pwsh deploy\push.ps1
```

它会：`mvn package` → `pnpm build` → 传 `be.jar` + `dist` → 服务器 `docker compose build backend web`
→ `up -d` → 跑四层自检。数据库容器不动，**数据不会掉**。

只想传现有产物（改过 compose/nginx 之类）：`pwsh deploy\push.ps1 -SkipBuild`

### 数据更新（POI 变了）

```bash
# 本地重新导出
pg_dump -U postgres -d Spatial -Fc -Z 6 -f deploy/geodata/Spatial.dump
# 上传后
scp deploy/geodata/Spatial.dump root@101.43.119.248:/www/wwwroot/serviceAnalysis/deploy/geodata/
ssh root@101.43.119.248 "cd /www/wwwroot/serviceAnalysis/deploy && ./deploy.sh restore && docker compose restart geoserver"
```

### 数据库 / SQL 变了（表结构、函数、索引）

`push.ps1` **不碰数据库**——它只换 jar 和 dist。`BE/db/*.sql` 改了必须单独 apply，否则代码在跑、
函数还是旧的（或者根本没有），接口会 404 / 500。2026-11-29 上 MVT 时就踩了这一下：
`/api/tiles/...` 全 404，因为服务器上一个瓦片函数都没有。

```powershell
# 一个个 apply，带 ON_ERROR_STOP，出错立刻停（管道进 psql = 逐条 autocommit，
# 前面建好的列不会回滚，再跑一次就是 IF NOT EXISTS 跳过）
Get-Content BE\db\05_mvt_poi.sql -Raw |
  ssh root@101.43.119.248 "cd /www/wwwroot/serviceAnalysis/deploy && docker compose exec -T db psql -U postgres -d Spatial -v ON_ERROR_STOP=1 -q"
```

三个必知的坑：

1. **`docker compose exec -T` 会吃掉 stdin**。用 `ssh "bash -s"` 跑一段脚本时，`psql` 会把脚本剩下的行
   当成 SQL 读走，表现是「只输出了第一条命令就静默结束」。每个 exec 后面补 `< /dev/null`。
2. **SQL 里的 CTE 名别撞关键字**。`05_mvt_poi.sql` 原来有个 CTE 叫 `full`，PG 18 直接
   `syntax error at or near "full"`——本地库里的函数是更早一版建的，所以本地一直"看着正常"，
   直到往空库上 apply 才炸。现在改叫 `dense`。
3. **apply 完要两端对字节**，别只看"函数存在"：

```sql
select md5(poi_mvt(9,418,210)), md5(grid_mvt(8,209,105)), octet_length(grid_mvt(7,105,52));
```

   本地与服务器三条结果一模一样（最后一项是 `0`，即 z<8 门控生效），才算两端同源。

### 运维命令

```bash
./deploy.sh ps            # 状态 + 实时内存
./deploy.sh logs backend  # 跟日志（db / geoserver / backend / web）
./deploy.sh check         # 四层自检
./deploy.sh gs-fix        # 重设 GeoServer 数据源口令（改了库口令后必跑）
./deploy.sh reload        # 改完 nginx.conf 热加载
./deploy.sh restore       # 重灌 dump
./deploy.sh down          # 停容器，数据卷保留
```

---

## 六、实测基线（线上这台机器）

| 项目 | 值 |
|---|---|
| 启动到可用 | 约 3 分钟（含首次 pg_restore 51MB） |
| 容器内存合计 | 约 762 MB |
| 宿主机内存 | 已用 1.9GB / 3.6GB，另有 4GB swap 兜底 |
| 镜像占用 | 约 1.3 GB（sa-db 677M + sa-backend 523M + sa-web 74M + sa-geoserver） |
| `/api/poi/nearby`（800m） | 124 个设施，正常 |
| `/api/poi/isochrone`（800m） | **1.168 km² / 吸附 11 m / 5.1 s / 88 KB** —— 与本地基线一致 |
| `/api/stats/coverage` | 洪山区 1940 个 / 3.77 个每 km² |
| WMS `wuhan:poi` | 600×450 PNG 118 KB |

### 地图出图性能：一次踩坑后的定稿（2026-11-06）

**症状**：缩放到街区级时 POI 迟迟不出现，屏幕上一直是"上一级放大后的灰色糊图"。

**真因不是网络、也不是协议**，按影响从大到小：

1. **GeoServer 内存贴顶（决定性的那个）**
   `-Xmx700m`，而容器 RSS 跑到 **1018MB / 上限 1074MB**。贴顶 → 持续 GC →
   一次出图从 0.15s 掉到 **1.25s**。
   已改：`-Xmx900m`，容器上限 `1.4G`。改完 RSS 稳定在 **457MB / 1367MB**。

2. **整屏渲染 vs 瓦片**，两条路都试过，最后是**混合**：
   | 图层 | 方式 | 为什么 |
   |---|---|---|
   | `wuhan:admin_area` | TileWMS（320px 瓦片） | 无标签，能命中浏览器缓存 |
   | `wuhan:grid_500m` | TileWMS | 无标签，纯面 |
   | `wuhan:poi` | **ImageWMS（整屏）** | 有名称标签，切瓦片会丢 |

3. **为什么 POI 不能用瓦片**（试过又退回来了）
   瓦片是逐张独立渲染再拼的，而 SLD 的标签规则是"放不下就整条不画"。
   像「中南财经政法大学(南湖校区)东区」这种长名字居中在点位上跨 200px，
   压在瓦片边缘就整条消失 —— 实测同一块地：**整屏出 4 条标签，切成两片瓦片只剩 1 条**。

4. **GeoServer 的 metatiling 在这台机器上用不了**
   `tiled=true` 需要**同时传 `tilesorigin`**，且**瓦片必须严格 256×256**。
   而浏览器是 125% 缩放，OpenLayers 按 devicePixelRatio 算出来发的是 `WIDTH=320`
   （见 nginx 日志）。实测加 `tiled=true` 前后两张图 **md5 完全相同**，参数被忽略。

5. **热态实测（1024×768 整屏，含图标+标签）**
   Z11 全市 0.43s / Z13 区级 0.12s / Z15 街区 0.15s / Z17 路口 0.056s
   —— 也就是说内存修好之后，整屏渲染本来就不是瓶颈。

> 顺带确认的两件事：
> - **我们自己域名是真 HTTP/2**（`curl --http2` 返回 `http_version=2`），
>   宝塔 nginx 还开着 `http3 on` + UDP 443。所以"6 并发"限制**不适用于 GeoServer 这条链路**。
>   只有天地图的底图瓦片是 http/1.1（第三方，改不了）。
> - 天地图 8 个子域实测都能返回同一张瓦片，把 `FE/.env` 里的 `t0` 改成 `t{0-7}`
>   即可让 OpenLayers 自动轮询（`expandUrl` 支持 `{0-7}` 数字范围），**代码不用改**。

### 两个「以为有用、实测没用」的改动（2026-11-06 试过又撤回）

留在这里是为了**不要再试一遍**。

**① 把 SLD 的 `overview` 下限从 50000 改到 12000 —— 无效，已回滚**

当时的假设：1:50000 ~ 1:12000 这一段图标规则不画、标签也不画，却仍在跑
SVG + 标签碰撞引擎，白白浪费。

实测否定了这个假设：
- 改完前后**响应体大小一个字节都没变**（Z12 都是 361,352 字节）→ 说明该段本来就没在渲染图标
- 把 Z12 那张图拉下来看，**画面里全是 3px 小圆点**，根本没有 SVG 图标

即 GeoServer 在低缩放下走的就是廉价圆点路径，与下限设多少无关。

**② 低缩放慢的真实原因：不是数据量，是画布面积**

同一 bbox（Z12）只改输出尺寸：

| 输出尺寸 | 比例尺 | 耗时 | 响应体 |
|---|---|---|---|
| 600×450 | 1:1,428,571 | 0.288 s | 88 KB |
| 1000×749 | 1:857,143 | 0.188 s | 160 KB |
| 1942×1455 | 1:441,371 | 0.235 s | 361 KB |

而**完全不含 POI** 的 `admin_area` 在 1942×1455 下也要 **0.183 s**。

结论：开销主要来自 **32.5 万像素的栅格化本身**，任何 WMS 图层都一样。
所以「低缩放慢」不是 POI 数据量的问题，SLD 层面没什么可挖的。

**③ 再往深挖一层：那 0.14s 是「POI 图层存在」的固定税，SLD 削不动**

把三层开销拆开（同一 bbox，`admin_area` 当对照组）：

| 场景 | 耗时 | 说明 |
|---|---|---|
| `admin_area` 100×100 | 0.010 s | 纯启动开销 |
| `admin_area` 1334×670 | 0.042 s | 像素 ×89 → 慢 4 倍 |
| `admin_area` 2668×1341 | 0.107 s | 像素再 ×4 → 慢 2.5 倍 |
| **`poi`** 1334×670 | 0.187 s | 比空图层多 **0.145 s** ← POI 图层附加 |
| **`poi`** 2668×1341 | 0.246 s | 只再涨 0.06 s |

为了确认这 0.145 s 是不是能靠 SLD 关掉，做了 A/B 试验（同一 bbox、2668×1341）：

| 配置 | 中位数 |
|---|---|
| A 原样式 | 0.261 s |
| B 给 label 规则加 `MinScaleDenominator=1`（等价于关掉标签） | 0.297 s |
| C 连 ExternalGraphic(SVG) 规则也一并关掉 | 0.247 s |

**全部落在 0.05 s 的噪声里，关得越多并没有越快。**

> 别再用「低缩放那 0.145s 能用 SLD 省掉」这种假设做事了——已经证伪三次。
> 要让这块消失只有一条路：换渲染架构（MVT），把栅格化搬去浏览器。

### `ratio: 1.5 → 1`：唯一见效的一刀（2026-11-06 上线）

OpenLayers 的 `ImageWMS` 有个 `ratio` 参数，作用是多画一圈留边，缩放时旧图够大就不用立刻重画。
但它把请求尺寸**对齐到瓦片网格的整数倍**，实际放大倍率比字面大得多：

| | 请求尺寸 | 像素 | 响应体 |
|---|---|---|---|
| `ratio: 1.5` | 2668×1341 | 3.58 M | **406 KB** |
| `ratio: 1` | 1778×893 | 1.58 M | **246 KB** |

（浏览器 125% 缩放、视口约 1423px 时实测；`2668 / (1423×1.25) ≈ 1.875`，不是 1.5）

实测收益：

| 指标 | 改前 | 改后 |
|---|---|---|
| 服务器耗时 | 0.258 s | **0.200 s** |
| 响应体 | 406 KB | **246 KB（−40%）** |
| 公网耗时（同 bbox 交替测） | 2575~3009 ms | **423~746 ms** |

代价：缩放瞬间图片被拉伸的幅度略大，糊一点点。

> 这条也说明白之前那个疑问「为什么底图快、POI 慢」：
> POI 一张图 406KB，底图瓦片一张才 15KB。链路一抖（那 2.6 秒的长尾），
> **大文件的惩罚是成倍的**，体积降 40% 比省那 0.06 秒计算值钱得多。

---

## 六-b、性能测量方法论（血泪教训）

2026-11-06 排查时，我因为**测量方法错**，先后得出过两个相反的结论，
第二次甚至差点把有效的改动判成"更慢"。教训记在这里。

### ❌ 错误做法：先打完 A 的 N 次，再打完 B 的 N 次

当时测「2668×1341 vs 1778×893」，得到：

```
ratio1.5  快通道 9 次 平均 610 ms
ratio1    慢通道 10 次 平均 2620 ms   ← 看起来"新版本慢 4 倍"
```

**真实原因**：前 10 个请求打在链路通畅的时段，后 10 个正好进入抖动周期。
测到的是**时间漂移**，不是尺寸差异。

### ✅ 正确做法：同 bbox、A/B 交替打

```
小 1778x893      423 ms   246 KB
大 2668x1341    2575 ms   406 KB
小 1778x893(复测) 423 ms   246 KB
大 2668x1341(复测) 2575 ms   406 KB   ← 立刻一致
```

### 三条硬规则

1. **交替测量**：A、B、A、B 交替，绝不"先跑完 A 再跑完 B"。
   链路性能随时间漂移，顺序测量会把漂移误判成变量差异。
2. **先排除服务端**：在服务器本地回环（`curl http://127.0.0.1:8088/...`）先测一遍。
   回环没有网络变量，如果本地差异符合预期、公网差异相反，那问题一定在链路或测量方法。
3. **别信单次**：这条链路的抖动幅度能到 8 倍（380ms ↔ 3000ms）。
   要么取多次中位数 + 看明细分布，要么按"快通道/慢通道"分组后分别比。

> 顺带：`docker stats` 的 MEM 含页缓存，不代表真实进程内存。
> 要看真实值得读 cgroup：`memory.stat` 里的 `anon` 字段。

---

## 七、排错

| 现象 | 先看哪里 |
|---|---|
| 页面能开、地图空白 | `docker compose logs geoserver`；多半数据源连不上 |
| 图层 500，日志有 `crypt1` / 密码 | `./deploy.sh gs-fix` 重设数据源口令 |
| **POI 图标是灰色方块** | `deploy/geoserver_data/www/icons/` 缺文件；补上后 `docker compose restart geoserver`（GeoServer 会缓存失败的图形） |
| **标签是 □□□ 豆腐块** | 镜像里没有中文字体；`docker exec sa_geoserver fc-list :lang=zh` 应该是 3 条（文泉驿）。见 §④ 的字体说明 |
| 图标正常但缩小后只剩小圆点 | 正常，`poi_icons.sld` 在分母 > 50000 时刻意画 3px 概览点 |
| **缩放后 POI 半天不出现、屏幕上是放大的糊图** | 先看 `docker stats sa_geoserver`：RSS 接近 `mem_limit` 就会持续 GC，出图从 0.15s 变 1.25s。见 §六「地图出图性能」 |
| **标签丢了一部分（尤其长名字）** | 是不是把 POI 层改成了 TileWMS？瓦片会丢跨边界标签，POI 必须用 ImageWMS |
| `/api/*` 502 | `docker compose logs backend`，Spring 没起来 |
| 前端接口 404 | `nginx.conf` 的 `location /api/`，`proxy_pass` 不能带路径 |
| 数据库容器反复重启 | `docker compose logs db`；看是不是 `PGDATA` 挂错位置 |
| 打开页面是宝塔默认页 | 反向代理没配对，或站点没开强制 HTTPS |
| HTTPS 无限跳转 | `#FORCE-HTTPS` 那段没按 `$scheme` 判断（宝塔 80/443 同块） |
| 拉镜像卡住不动 | 这台机器走 `mirror.ccs.tencentyun.com`（腾讯云内网源），别用公网镜像站 |
