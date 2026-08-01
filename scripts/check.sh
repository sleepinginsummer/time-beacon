#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR/backend"
go test ./...
cd "$ROOT_DIR/frontend"
node node_modules/typescript/bin/tsc -b
node node_modules/vite/bin/vite.js build
python3 - <<'PY'
import json, pathlib
root=pathlib.Path('dist')
manifest=json.loads((root/'manifest.webmanifest').read_text())
assert manifest['display']=='standalone', manifest
assert (root/'sw.js').exists(), 'sw.js missing'
print('PWA manifest/sw check ok')
PY
