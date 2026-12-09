#!/usr/bin/env bash
# 服务器端清理脚本：清掉过期的部署备份与残留部署包，只保留最新一份备份
# 用法：通过 SSH CLI 的 exec --no-cache --command-file deploy/cleanup.sh 执行
# 保留：当前 app/、最新一份 app-update-* 目录、time-beacon:latest、最新一个 time-beacon 备份镜像
set -euo pipefail
cd /opt/time-beacon

echo "[cleanup] 开始，当前占用: $(du -sh . | cut -f1)"

# ---------- 1. 残留部署包（本地构建镜像发布时上传的镜像包、旧版 app 包） ----------
for f in time-beacon-image.tar.gz time-beacon-app-update.tar; do
  if [ -f "$f" ]; then
    rm -f "$f"
    echo "[cleanup] 删除部署包 $f"
  fi
done

# ---------- 2. 旧版本目录：只留最新一份（目录名即时间戳，按名排序即按时间排序） ----------
shopt -s nullglob
dirs=(app-update-*/)
if [ ${#dirs[@]} -gt 1 ]; then
  keep="${dirs[${#dirs[@]}-1]%/}"
  for d in "${dirs[@]}"; do
    d="${d%/}"
    [ "$d" = "$keep" ] && continue
    rm -rf "$d"
    echo "[cleanup] 删除旧备份目录 $d"
  done
  echo "[cleanup] 保留备份目录 $keep"
elif [ ${#dirs[@]} -eq 1 ]; then
  echo "[cleanup] 仅一份备份目录，保留 ${dirs[0]%/}"
else
  echo "[cleanup] 无备份目录"
fi

# ---------- 3. 镜像：只留 latest 与最新一个备份标签 ----------
mapfile -t tags < <(docker images --format '{{.Repository}}:{{.Tag}}' --filter 'reference=time-beacon:*' | grep -v ':latest$' | sort)
if [ ${#tags[@]} -gt 1 ]; then
  keep_tag="${tags[${#tags[@]}-1]}"
  for t in "${tags[@]}"; do
    [ "$t" = "$keep_tag" ] && continue
    docker rmi "$t" >/dev/null
    echo "[cleanup] 删除冗余镜像标签 $t"
  done
  echo "[cleanup] 保留备份镜像 $keep_tag"
elif [ ${#tags[@]} -eq 1 ]; then
  echo "[cleanup] 仅一个备份镜像，保留 ${tags[0]}"
fi

# ---------- 4. 结果 ----------
echo "[cleanup] 清理后占用: $(du -sh . | cut -f1)"
ls -1d app-update-* 2>/dev/null || true
docker images --format '{{.Repository}}:{{.Tag}} {{.Size}}' --filter 'reference=time-beacon:*'
curl -s -o /dev/null -w '[cleanup] 首页健康检查: HTTP %{http_code}\n' http://127.0.0.1:18080/
