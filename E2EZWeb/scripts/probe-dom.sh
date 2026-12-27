#!/usr/bin/env bash
# E2EZ のページを macOS の WKWebView に表示し、本番の読み取り JS と axe-core を流す(デバイスも swift build も使わない)。
# 使い方: scripts/probe-dom.sh [<画像の置き場>]。終了コード: 0 = 期待どおり / 1 = 期待と違う / 2 = 試しが成り立たない
set -uo pipefail
cd "$(dirname "$0")/.." || exit 2
fail() { echo "❌ $1" >&2; exit 2; }
AXE=node_modules/axe-core/axe.min.js
[ -f "$AXE" ] || fail "axe-core がありません(npm ci)"
[ -f dist/index.html ] || fail "dist がありません(npm run build)"
[ -z "$(find src public index.html package.json vite.config.js -newer dist/index.html -type f | head -1)" ] || fail "dist が src より古い(npm run build)"
WORK="$(mktemp -d)" || exit 2
OUT="${1:-$WORK/shots}"; mkdir -p "$OUT" || exit 2
SERVER=""
trap '[ -z "$SERVER" ] || kill "$SERVER" 2>/dev/null; rm -rf "$WORK"' EXIT
swiftc -parse-as-library -swift-version 5 -o "$WORK/probe" scripts/probe-dom.swift scripts/host-types.swift "${DOM_SOURCE:-../Sources/FTCore/WebViewDOMSnapshot.swift}" || fail "コンパイルできません"
read -r PORT FRAME_PORT < <(python3 -c 'import socket
a, b = socket.socket(), socket.socket()
a.bind(("127.0.0.1", 0)); b.bind(("127.0.0.1", 0)); print(a.getsockname()[1], b.getsockname()[1])')
[ -n "${FRAME_PORT:-}" ] || fail "空きポートが取れません"
PORT="$PORT" FRAME_PORT="$FRAME_PORT" node server/server.mjs >"$WORK/server.log" 2>&1 &
SERVER=$!
for _ in $(seq 50); do curl -fsS "http://127.0.0.1:$PORT/health" >/dev/null 2>&1 && break; sleep 0.1; done
curl -fsS "http://127.0.0.1:$PORT/health" >/dev/null || { cat "$WORK/server.log" >&2; fail "サーバーが起きません"; }
"$WORK/probe" "http://127.0.0.1:$PORT" "$OUT" "$AXE" "http://127.0.0.1:$FRAME_PORT"
CODE=$?
[ "$CODE" -le 1 ] || exit 2
exit "$CODE"
