#!/usr/bin/env bash
# =====================================================================
#  部署管理脚本（在服务器上的 deploy/ 目录里执行）
#
#    ./deploy.sh build       构建后端 + 前端镜像
#    ./deploy.sh up          启动整套并自动修好 GeoServer 数据源密码
#    ./deploy.sh check       四层自检：静态页 / 后端 / 连库 / GeoServer 出图
#    ./deploy.sh gs-fix      单独修 GeoServer 数据源密码（幂等，可反复跑）
#    ./deploy.sh ps          看容器状态与内存占用
#    ./deploy.sh logs [svc]  跟日志
#    ./deploy.sh restore     重新灌 dump（会覆盖现有数据）
#    ./deploy.sh reload      改完 nginx.conf 后热加载
#    ./deploy.sh down        停止并移除容器（数据卷保留）
#    ./deploy.sh purge       停掉并删数据卷（数据库清空，慎用）
# =====================================================================
set -euo pipefail
cd "$(dirname "$0")"

COMPOSE="docker compose"

# ---- 读 .env：不用 source，因为 tk 的 URL 里有 & 和 { }，交给 shell 会出事 ----
env_get() {
  [ -f .env ] || return 1
  sed -n "s/^$1=//p" .env | sed "s/^'//; s/'$//" | tail -n 1
}

need_env() {
  if [ ! -f .env ]; then
    echo "✗ 没有 .env —— 先执行：cp .env.example .env && vi .env"
    exit 1
  fi
}

port() { local p; p=$(env_get WEB_PORT); echo "${p:-8088}"; }

# ---- 把 GeoServer 数据源的 host 从 localhost 改成容器名 db（幂等） ----
patch_datastore_host() {
  local f=geoserver_data/workspaces/wuhan/spatial_db/datastore.xml
  [ -f "$f" ] || { echo "✗ 找不到 $f（GeoServer 数据目录没传上来？）"; exit 1; }
  if grep -q '<entry key="host">localhost</entry>' "$f"; then
    sed -i 's|<entry key="host">localhost</entry>|<entry key="host">db</entry>|' "$f"
    echo "✓ GeoServer 数据源 host：localhost → db"
  else
    echo "· GeoServer 数据源 host 已是 db，跳过"
  fi
}

wait_db() {
  echo "· 等数据库 healthy（首次要 pg_restore 51MB，最多等 10 分钟）"
  local i s
  for i in $(seq 1 120); do
    s=$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' sa_db 2>/dev/null || echo none)
    case "$s" in
      healthy)   echo "✓ 数据库就绪"; return 0 ;;
      unhealthy) echo "✗ 数据库 unhealthy —— docker logs sa_db 看原因"; return 1 ;;
    esac
    sleep 5
  done
  echo "✗ 等待超时 —— docker logs sa_db"; return 1
}

wait_gs() {
  local i code
  echo "· 等 GeoServer 起来（JVM 启动约 40-90 秒）"
  for i in $(seq 1 60); do
    # 直连容器（127.0.0.1:18080），不经过 web 容器那个会返回 403 的 nginx
    code=$(curl -s -o /dev/null -w '%{http_code}' -m 5 \
           "http://127.0.0.1:18080/geoserver/web/" 2>/dev/null || echo 000)
    if [ "$code" = "200" ] || [ "$code" = "302" ]; then
      echo "✓ GeoServer 已应答 (HTTP $code)"; return 0
    fi
    sleep 3
  done
  echo "✗ GeoServer 没起来 —— docker logs sa_geoserver"; return 1
}

# =====================================================================
#  ★ 关键一步：GeoServer 的数据源密码
#
#  本地 datastore.xml 里存的是 crypt1:xxxx（用 geoserver.jceks 加密的，
#  加密的是本地那个旧密码）。服务器上数据库换成了新密码，所以必须让
#  GeoServer 重新记一遍 —— 办法是走它的 REST 接口把 connectionParameters
#  里的 passwd 换成明文新密码，GeoServer 收到后会自己重新加密存盘。
#
#  为什么不用 sed 直接改 datastore.xml：把明文写进文件里没问题，
#  但 GeoServer 对「没有 crypt 前缀的值」的处理不可靠，走 REST 才是它认的路子。
# =====================================================================
gs_fix_datastore() {
  need_env
  local gspw pw base tmp
  gspw=$(env_get GEOSERVER_ADMIN_PASSWORD); gspw=${gspw:-geoserver}
  pw=$(env_get POSTGRES_PASSWORD)
  base="http://127.0.0.1:18080/geoserver"
  tmp=$(mktemp)

  echo "· 读当前数据源配置"
  if ! curl -fsS -u "admin:$gspw" "$base/rest/workspaces/wuhan/datastores/spatial_db.xml" -o "$tmp"; then
    echo "✗ 读不到数据源配置（GeoServer 管理密码不对？先看 .env 的 GEOSERVER_ADMIN_PASSWORD）"
    rm -f "$tmp"; return 1
  fi

  # 把 passwd 整个 entry 换成明文新密码（GeoServer 收到后会重新加密）
  if grep -q '<entry key="passwd">' "$tmp"; then
    sed -i "s|<entry key=\"passwd\">[^<]*</entry>|<entry key=\"passwd\">${pw}</entry>|" "$tmp"
  else
    sed -i "s|</connectionParameters>|  <entry key=\"passwd\">${pw}</entry>\n  </connectionParameters>|" "$tmp"
  fi

  echo "· 写回（GeoServer 会自己加密）"
  local code
  code=$(curl -s -o /dev/null -w '%{http_code}' -u "admin:$gspw" -X PUT \
         -H "Content-Type: application/xml" --data-binary @"$tmp" \
         "$base/rest/workspaces/wuhan/datastores/spatial_db.xml")
  rm -f "$tmp"

  if [ "$code" = "200" ] || [ "$code" = "201" ]; then
    echo "✓ 数据源密码已更新"
  else
    echo "✗ 写回失败 HTTP $code"; return 1
  fi

  echo "· 让 GeoServer 重新读一遍配置"
  curl -s -o /dev/null -u "admin:$gspw" -X POST -H "Content-Type: text/plain" \
       --data "wuhan" "$base/rest/reload" || true

  # 顺手把默认的 admin/geoserver 换掉（改过一次之后这条会返回 200 或 400，不影响）
  local newadmin; newadmin=$(env_get GEOSERVER_ADMIN_NEW_PASSWORD)
  if [ -n "$newadmin" ] && [ "$gspw" != "$newadmin" ]; then
    local c2
    c2=$(curl -s -o /dev/null -w '%{http_code}' -u "admin:$gspw" -X PUT \
         -H "Content-Type: application/json" \
         --data "{\"newPassword\":\"$newadmin\"}" "$base/rest/security/self/password")
    if [ "$c2" = "200" ]; then
      echo "✓ GeoServer 管理密码已从默认值换掉（新密码在 .env 的 GEOSERVER_ADMIN_NEW_PASSWORD）"
      sed -i "s|^GEOSERVER_ADMIN_PASSWORD=.*|GEOSERVER_ADMIN_PASSWORD=${newadmin}|" .env
    else
      echo "· 管理密码未改动（HTTP $c2）—— 继续，不影响出图"
    fi
  fi
}

wait_gs_layer() {
  echo "· 验证图层能否真的出图"
  local code
  code=$(curl -s -o /dev/null -w '%{http_code}' -m 60 \
    "http://127.0.0.1:18080/geoserver/wuhan/wms?service=WMS&version=1.1.0&request=GetMap&layers=wuhan:poi&bbox=114.20,30.50,114.40,30.65&width=400&height=300&srs=EPSG:4326&format=image/png")
  if [ "$code" = "200" ]; then
    echo "✓ 图层出图正常"; return 0
  fi
  echo "✗ 图层出图失败 HTTP $code（多半还是数据源密码）"; return 1
}

cmd_build() {
  need_env; patch_datastore_host
  $COMPOSE build
}

cmd_up() {
  need_env; patch_datastore_host
  $COMPOSE up -d
  wait_db
  wait_gs
  gs_fix_datastore || echo "⚠ 数据源密码没修好，手动跑 ./deploy.sh gs-fix"
  wait_gs_layer || true
  cmd_check || true
}

cmd_check() {
  local base="http://127.0.0.1:$(port)"
  echo
  echo "=============== 四层自检 ($base) ==============="
  printf "1) 前端页面       "; curl -fsS -o /dev/null -w "HTTP %{http_code}  %{size_download} 字节\n" "$base/" 2>/dev/null || echo "✗ 失败"
  printf "2) 后端存活       "; curl -fsS -m 10 "$base/api/hello" 2>/dev/null | head -c 100; echo
  printf "3) 数据库连通     "; curl -fsS -m 10 "$base/api/ping-db" 2>/dev/null | head -c 100; echo
  printf "4) GeoServer 出图 "; curl -fsS -m 60 -o /dev/null -w "HTTP %{http_code}  %{size_download} 字节\n" \
      "$base/geoserver/wuhan/wms?service=WMS&version=1.1.0&request=GetMap&layers=wuhan:poi&bbox=114.20,30.50,114.40,30.65&width=400&height=300&srs=EPSG:4326&format=image/png" 2>/dev/null || echo "✗ 失败"
  echo "================================================="
}

cmd_ps() {
  $COMPOSE ps
  echo
  docker stats --no-stream --format "table {{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}\t{{.MemPerc}}" \
    sa_db sa_geoserver sa_backend sa_web 2>/dev/null || true
}

cmd_restore() {
  need_env
  [ -f geodata/Spatial.dump ] || { echo "✗ 缺 geodata/Spatial.dump"; exit 1; }
  echo "· 重新导入（覆盖同名对象）"
  $COMPOSE exec -T db pg_restore -U postgres -d Spatial \
      --clean --if-exists --no-owner --no-privileges /geodata/Spatial.dump 2>&1 | tail -n 15 || true
  echo "· 刷新统计信息"
  $COMPOSE exec -T db psql -U postgres -d Spatial -c "analyze;" >/dev/null
  echo "✓ 完成 —— 跑 ./deploy.sh check 复核"
}

cmd_down() { $COMPOSE down; }
cmd_purge() {
  echo "⚠ 这会删掉 sa_db_data 卷（数据库整个清空，只能靠 dump 重灌）"
  read -r -p "确认？输入 yes: " a
  [ "$a" = yes ] || { echo "已取消"; exit 0; }
  $COMPOSE down -v
}
cmd_logs()   { $COMPOSE logs -f --tail=200 "${1:-}"; }
cmd_reload() { docker exec sa_web nginx -s reload && echo "✓ nginx 已重载"; }

case "${1:-help}" in
  build)   cmd_build ;;
  up)      cmd_up ;;
  check)   cmd_check ;;
  gs-fix)  gs_fix_datastore ;;
  ps)      cmd_ps ;;
  logs)    shift; cmd_logs "${1:-}" ;;
  restore) cmd_restore ;;
  down)    cmd_down ;;
  purge)   cmd_purge ;;
  reload)  cmd_reload ;;
  *)
    sed -n '3,15p' "$0" | sed 's/^# \{0,1\}//'
    ;;
esac
