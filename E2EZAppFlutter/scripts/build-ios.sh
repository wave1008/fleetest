#!/usr/bin/env bash
# E2EZAppFlutter を iOS シミュレータ向け Debug ビルドし dist/ios-simulator/ へ配置する。
#
# **`flutter build ios --simulator` は使えない**(E2EYAppFlutter と同じ罠。Flutter 3.44.7 / Xcode 27):
# universal(x86_64+arm64)を要求する内部チェックが lipo の出力と食い違い、
#   Target debug_unpack_ios failed: Binary .../Flutter.framework/Flutter does not contain
#   architectures "arm64 x86_64"
# で必ず落ちる(lipo -info では両方入っている)。arm64 固定で xcodebuild を直接叩いて回避する。
set -euo pipefail

cd "$(dirname "$0")/.."

command -v flutter >/dev/null 2>&1 || { echo "flutter 未インストール('brew install --cask flutter')" >&2; exit 1; }

flutter pub get

# Generated.xcconfig は git 管理外で、作ったときのクローンの場所を FLUTTER_APPLICATION_PATH に焼き込む。リポジトリを移した・
# 改名した後は古い場所を指したまま残り、xcodebuild の 'Run Prepare Flutter Framework Script' が
# 'ProcessException: No such file or directory' で落ちる(ソースが変わって作り直しが走るまで表に出ない)。今の場所と違えば作り直す
if ! grep -qx "FLUTTER_APPLICATION_PATH=$(pwd -P)" ios/Flutter/Generated.xcconfig 2>/dev/null; then
  flutter build ios --config-only --simulator --debug
fi

xcodebuild -workspace ios/Runner.xcworkspace -scheme Runner -configuration Debug \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build/ios-derived \
  CODE_SIGNING_ALLOWED=NO ARCHS=arm64 EXCLUDED_ARCHS=x86_64 ONLY_ACTIVE_ARCH=NO build

OUT_DIR="dist/ios-simulator"
mkdir -p "$OUT_DIR"
APP_SRC="build/ios-derived/Build/Products/Debug-iphonesimulator/Runner.app"
APP_DST="$OUT_DIR/FTE2EZFlutter.app"
# .app 名は cosmetic。fleetest/simctl の install 判定は中身の Info.plist の bundle id で行う。
rsync -a --delete "$APP_SRC/" "$APP_DST/"
# rsync -a は mtime を保存するので成果物の時刻が進まず、Scripts/e2e.sh の needs_rebuild が
# 毎回真になる(ソースが常に新しく見える)。touch を消すと実行のたびに再ビルドが走る。
touch "$APP_DST"

echo "built: $APP_DST"
