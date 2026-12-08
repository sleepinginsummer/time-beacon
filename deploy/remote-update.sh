#!/usr/bin/env bash
# 服务器端更新脚本：由 scripts/deploy.sh 通过 agentsshcli --command-file 执行
# 前提：/opt/time-beacon 下已上传 time-beacon-app-update.tar.gz 、Dockerfile.remote 与 deploy/certs
set -euo pipefail
cd /opt/time-beacon

TS="$(date +%Y%m%d%H%M%S)"

# 1. 整体保留旧目录，随后解包到干净目录，避免旧资源混入新版本。
mv app "app-update-${TS}"
echo "[deploy] 已备份当前版本 -> app-update-${TS}"

# 2. 解包新版本（app/subscription-server + app/public）
tar xzf time-beacon-app-update.tar.gz

# 4. 构建镜像
docker build -f Dockerfile.remote -t time-beacon:latest .

# 5. 重建并启动容器
docker compose up -d --force-recreate time-beacon

# 6. 验证：容器状态 + 本地健康检查
sleep 3
docker ps --filter name=time-beacon --format '[deploy] 容器状态: {{.Status}}'
HTTP_CODE="$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:18080/ || true)"
echo "[deploy] 本地健康检查: HTTP ${HTTP_CODE}"
[ "$HTTP_CODE" = "200" ] || { echo "[deploy] 健康检查失败，请检查 docker logs time-beacon"; exit 1; }
echo "[deploy] 更新完成"
