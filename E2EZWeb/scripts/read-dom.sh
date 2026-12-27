#!/usr/bin/env bash
# ページを1つ開き、fleetest がどう読むか(要素の一覧)と画像を出す。dist には触らず、毎回別の場所へビルドする(同時に何本走らせてもよい)。
# 使い方: scripts/read-dom.sh <パス> <画像.png> [--width 402] [--height 2200] [操作の JS …]
#   例: scripts/read-dom.sh /noa11y/catalog/buttons /tmp/b.png "document.getElementById('btn_menu').click()"
set -euo pipefail
cd "$(dirname "$0")/.."
PAGE="$1" IMAGE="$2"; shift 2
WIDTH=402 HEIGHT=2200
while [ "${1:-}" = --width ] || [ "${1:-}" = --height ]; do
  if [ "$1" = --width ]; then WIDTH="$2"; else HEIGHT="$2"; fi; shift 2
done
WORK="$(mktemp -d)"; SERVER=""
trap '[ -z "$SERVER" ] || kill "$SERVER" 2>/dev/null; rm -rf "$WORK"' EXIT
# 同じプロジェクトの vite build は1本ずつ(vite が後から来た方を断る)。1本 0.2 秒ほどなので空くまで待つ
for _ in $(seq 60); do
  if npx vite build --outDir "$WORK/dist" --emptyOutDir --logLevel error >"$WORK/build.log" 2>&1; then break; fi
  grep -q "Found another Vite build process" "$WORK/build.log" || break
  sleep 0.5
done
[ -f "$WORK/dist/index.html" ] || { cat "$WORK/build.log" >&2; exit 1; }
swiftc -parse-as-library -swift-version 5 -o "$WORK/read" scripts/read-dom.swift scripts/host-types.swift "${DOM_SOURCE:-../Sources/FTCore/WebViewDOMSnapshot.swift}"
read -r PORT FRAME_PORT < <(python3 -c 'import socket
a, b = socket.socket(), socket.socket()
a.bind(("127.0.0.1", 0)); b.bind(("127.0.0.1", 0)); print(a.getsockname()[1], b.getsockname()[1])')
DIST="$WORK/dist" PORT="$PORT" FRAME_PORT="$FRAME_PORT" node server/server.mjs >"$WORK/server.log" 2>&1 &
SERVER=$!
for _ in $(seq 50); do curl -fsS "http://127.0.0.1:$PORT/health" >/dev/null 2>&1 && break; sleep 0.1; done
"$WORK/read" "http://127.0.0.1:$PORT$PAGE" "$WIDTH" "$HEIGHT" "$IMAGE" "$@"
