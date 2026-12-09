#!/usr/bin/env bash
# 一键部署脚本：本地构建 -> 打包 -> 上传 -> 服务器更新 -> 验证
# 用法: bash scripts/deploy.sh [连接名]   默认连接名: syy阿里云
# 依赖: agentsshcli（见 ~/.agents/skills/agent-ssh-cli）、Go、Node.js
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SERVER="${1:-syy阿里云}"
cd "$ROOT"

# ---------- 前置检查 ----------
command -v agentsshcli >/dev/null || { echo "[deploy] 缺少 agentsshcli，请先安装"; exit 1; }
agentsshcli list | grep -q "\"name\": \"$SERVER\"" || { echo "[deploy] 连接不存在: $SERVER"; exit 1; }
[ -f deploy/Dockerfile.remote ] || { echo "[deploy] 缺少 deploy/Dockerfile.remote"; exit 1; }

# ---------- 1. 构建验证（后端 go test + 前端 tsc/vite build + PWA 检查） ----------
echo "[deploy] 1/6 运行 scripts/check.sh 构建验证..."
bash scripts/check.sh

# ---------- 2. 构建 Linux amd64 后端二进制（服务器为 x86_64，勿忘指定 GOARCH） ----------
echo "[deploy] 2/6 构建 Linux amd64 后端..."
mkdir -p app/public
(cd backend && CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -o ../app/subscription-server ./cmd/server)

# ---------- 3. 组装前端产物 ----------
echo "[deploy] 3/6 组装前端产物..."
# 整目录重建：cp 覆盖已有文件时会保留旧文件的权限位，旧产物若带 700 会随镜像带进去
rm -rf app/public
mkdir -p app/public
cp -r frontend/dist/* app/public/

# ---------- 4. 打包（排除 macOS ._ 元数据文件） ----------
echo "[deploy] 4/6 打包..."
COPYFILE_DISABLE=1 tar czf /tmp/time-beacon-app-update.tar.gz app/

# ---------- 5. 上传部署包与构建用 Dockerfile ----------
echo "[deploy] 5/6 上传到 $SERVER ..."
agentsshcli upload --no-cache "$SERVER" /tmp/time-beacon-app-update.tar.gz /opt/time-beacon/time-beacon-app-update.tar.gz
agentsshcli upload --no-cache "$SERVER" deploy/Dockerfile.remote /opt/time-beacon/Dockerfile.remote
agentsshcli upload --no-cache --recursive "$SERVER" deploy/certs /opt/time-beacon/deploy/certs

# ---------- 6. 服务器端执行更新（备份 -> 清理 -> 构建 -> 重启 -> 验证） ----------
echo "[deploy] 6/6 服务器执行更新（备份、重建容器）..."
agentsshcli exec --no-cache --timeout 300000 --connection "$SERVER" --command-file deploy/remote-update.sh

echo "[deploy] 全部完成"
