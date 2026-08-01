#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
: "${MYSQL_DSN:?请先设置 MYSQL_DSN，例如 user:password@tcp(host:3306)/database?parseTime=true&loc=Local}"
export APP_PORT="${APP_PORT:-18080}"
export APP_BASE_URL="${APP_BASE_URL:-http://127.0.0.1:${APP_PORT}}"
export JWT_SECRET="${JWT_SECRET:-integration-secret}"
cd "$ROOT_DIR/backend"
go run ./cmd/server > /tmp/subscription-management-backend.log 2>&1 &
SERVER_PID=$!
cleanup(){ kill "$SERVER_PID" 2>/dev/null || true; }
trap cleanup EXIT
for i in {1..30}; do
  if curl -sS "http://127.0.0.1:${APP_PORT}/api/auth/login" -X POST -H 'Content-Type: application/json' -d '{}' >/dev/null 2>&1; then break; fi
  sleep 1
  if ! kill -0 "$SERVER_PID" 2>/dev/null; then cat /tmp/subscription-management-backend.log; exit 1; fi
done
USER="it_$(date +%s)"
PASS="Passw0rd!"
TOKEN=$(curl -sS "http://127.0.0.1:${APP_PORT}/api/auth/register" -X POST -H 'Content-Type: application/json' -d "{\"username\":\"$USER\",\"password\":\"$PASS\"}" | python3 -c 'import sys,json; print(json.load(sys.stdin)["data"]["token"])')
AUTH=(-H "Authorization: Bearer ${TOKEN}" -H 'Content-Type: application/json')
curl -sS "http://127.0.0.1:${APP_PORT}/api/tag/create" -X POST "${AUTH[@]}" -d '{"name":"AI","color":"#0f766e"}' >/dev/null
TAG_ID=$(curl -sS "http://127.0.0.1:${APP_PORT}/api/tag/list" -X POST "${AUTH[@]}" -d '{}' | python3 -c 'import sys,json; print(json.load(sys.stdin)["data"][0]["id"])')
curl -sS "http://127.0.0.1:${APP_PORT}/api/subscription/create" -X POST "${AUTH[@]}" -d "{\"name\":\"ChatGPT Plus\",\"note\":\"测试订阅\",\"periodType\":\"month\",\"periodValue\":1,\"startDate\":\"2026-06-07\",\"tagIds\":[${TAG_ID}]}" >/dev/null
curl -sS "http://127.0.0.1:${APP_PORT}/api/notificationRule/saveBatch" -X POST "${AUTH[@]}" -d '{"days":[3]}' >/dev/null
curl -sS "http://127.0.0.1:${APP_PORT}/api/notificationEmail/create" -X POST "${AUTH[@]}" -d '{"email":"test@example.com"}' >/dev/null
curl -sS "http://127.0.0.1:${APP_PORT}/api/calendarLink/create" -X POST "${AUTH[@]}" -d '{"remark":"iPhone 日历"}' >/dev/null
ICS_URL=$(curl -sS "http://127.0.0.1:${APP_PORT}/api/calendarLink/page" -X POST "${AUTH[@]}" -d '{}' | python3 -c 'import sys,json; print(json.load(sys.stdin)["data"][0]["url"])')
curl -sS "$ICS_URL" | tee /tmp/subscription-management-test.ics | grep -q 'BEGIN:VCALENDAR'
curl -sS "http://127.0.0.1:${APP_PORT}/api/subscription/exportCsv" -X POST -H "Authorization: Bearer ${TOKEN}" | tee /tmp/subscription-management-test.csv | grep -q 'ChatGPT Plus'
echo "integration ok"
