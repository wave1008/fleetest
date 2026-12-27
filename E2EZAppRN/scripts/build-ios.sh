#!/usr/bin/env bash
# E2EZAppRN を iOS シミュレータ向け Release ビルドし dist/ios-simulator/ へ配置する。
#
# RN の Debug 構成は Metro 常時接続が前提(JS がバンドルに同梱されない)なので E2E には使えない。
# Release は xcodebuild のビルドフェーズが JS バンドルを同梱するため、これを使う。
set -euo pipefail

cd "$(dirname "$0")/.."

# 依存を lock に揃えてからビルドする(Scripts/rn-deps.sh)
. ../Scripts/rn-deps.sh
. ../Scripts/sut-rebuild.sh
rn_sync_node_modules
rn_sync_pods

command -v xcodebuild >/dev/null 2>&1 || { echo "xcodebuild 未インストール" >&2; exit 1; }

xcodebuild -workspace ios/FTE2EZRN.xcworkspace -scheme FTE2EZRN -configuration Release \
  -sdk iphonesimulator -derivedDataPath build/ios-derived \
  CODE_SIGNING_ALLOWED=NO ARCHS=arm64 ONLY_ACTIVE_ARCH=NO build

# 登録表が空のビルドは起動直後に落ちる(Scripts/sut-rebuild.sh)。成果物を置く前に止める
rn_assert_provider_registered "$PWD"

OUT_DIR="dist/ios-simulator"
mkdir -p "$OUT_DIR"
APP_SRC="build/ios-derived/Build/Products/Release-iphonesimulator/FTE2EZRN.app"
APP_DST="$OUT_DIR/FTE2EZRN.app"
rsync -a --delete "$APP_SRC/" "$APP_DST/"
# rsync -a は mtime を保存するので成果物の時刻が進まず、Scripts/e2e.sh の needs_rebuild が
# 毎回真になる(ソースが常に新しく見える)。touch を消すと実行のたびに再ビルドが走る。
touch "$APP_DST"

echo "built: $APP_DST"
