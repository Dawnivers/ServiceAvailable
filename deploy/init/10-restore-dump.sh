#!/bin/sh
# =====================================================================
#  首次初始化数据库时自动执行（postgres 镜像的 /docker-entrypoint-initdb.d 机制）
#
#  触发条件：sa_db_data 这个 volume 是空的（第一次 up，或者 volume 被删掉）
#  之后再启动不会重复执行 —— 想重新灌数据用 ./deploy.sh restore
#
#  为什么放在 initdb 里：让「一台干净机器 + ./deploy.sh up」一步到位，
#  不用人工记得还要 restore 一次
# =====================================================================
set -e

DUMP=/geodata/Spatial.dump

if [ ! -f "$DUMP" ]; then
  echo "[init] 没找到 $DUMP，跳过恢复（数据库将是空的）"
  exit 0
fi

echo "[init] 发现 dump：$(du -h "$DUMP" | cut -f1)，开始恢复到库 $POSTGRES_DB ..."
START=$(date +%s)

# --no-owner / --no-privileges：dump 里带的是 Windows 上的角色信息，这里不需要
# 恢复期间的 "already exists" 之类告警不算失败，所以末尾兜一下不中断启动
pg_restore -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
           --no-owner --no-privileges --no-comments \
           "$DUMP" 2>&1 | tail -n 20 || true

END=$(date +%s)
echo "[init] 恢复结束，用时 $((END-START)) 秒"

# 自检：三个关键表是否都在
psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c \
  "select relname, n_live_tup from pg_stat_user_tables
    where relname in ('poi','walk_ways','grid_500m','admin_area')
    order by relname;"
