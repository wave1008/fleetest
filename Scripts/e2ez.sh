#!/usr/bin/env bash
#
# WebView の中の本物の Web アプリ(予約サイト)を操作する E2E(E2EZ)を回す。共通契約の5 SUT は Scripts/e2e.sh・
# 定番部品は Scripts/e2ex.sh・実アプリの作りは Scripts/e2ey.sh。画面は Web だけにあり(E2EZWeb/)、殻は WebView を出すだけ:
#   cmp / flutter / rn(ios + android)・android-native・ios-native → TestProjects/E2EZ-*
# 契約は E2EZWeb/docs/ui-contract.md。**Web アプリのサーバーは、このスクリプトがデバイスを回す機械で起こし、終わったら止める**
# (iOS Simulator は 127.0.0.1・Android Emulator は 10.0.2.2 で同じ機械の 18090 / 18091 を見る)。
#
# 使い方(オプションの意味は Scripts/e2e.sh に揃えてある):
#   Scripts/e2ez.sh                 # 全 SUT。iOS は inapp-boost モード(利用者の既定)と Android
#   Scripts/e2ez.sh --cmp           # SUT を絞る(--flutter / --rn / --android-native / --ios-native も同様。併記可)
#   Scripts/e2ez.sh --ios-xcuitest  # **iOS だけ**を xcuitest モードで(--ios-inapp-boost も同様)
#                                   # Web の #id を使うシナリオは xcuitest では通らない(OS のアクセシビリティに id が出ない。2026-12-28 は 57 件中 51 件)
#   Scripts/e2ez.sh --ios           # OS を絞る(--android も同様)
#   Scripts/e2ez.sh --rebuild       # SUT を必ず再ビルドしてから実行
#   Scripts/e2ez.sh --serve         # サーバーだけを起こして Ctrl-C まで動かす(シナリオを書く・1本だけ `fleetest run` で回すとき)
#   Scripts/e2ez.sh --build-only    # SUT の鮮度を確かめて要ればビルドするだけ(run しない)。Scripts/regress.py は E2EZ を含まない
#                                   # (回す機械ごとに Web のサーバーが要る)= 回帰では機械ごとに --on で回す
#   Scripts/e2ez.sh --record        # 録画する(既定は録画しない = `--set record=false`。回帰は録画しないのが既定)
#   Scripts/e2ez.sh --on M1Ultra    # **丸ごとその機械で回す**(ssh でランナーのクローンに入り、そこで SUT をビルドして
#                                   # そこのデバイスで実行する。残りの引数はそのまま向こうへ渡す)。向こうで動くのは
#                                   # align 済みのツールの中身 + そこの clone の中身なので、ツールを直したら
#                                   # Scripts/align.sh(未コミットの変更も送る)→ これ、の順。E2EZ の既定はこの Mac(SUT もここでビルドする。
#                                   # docs/sut-framework-upgrade.md)。
#                                   # 向こうに要る道具(Flutter / CocoaPods / node)は ~/.zprofile の
#                                   # fleetest-tools ブロックの PATH にある
#
# **プロファイルは -01〜-08 の8台を名前で指す(udid を持たない)**ので、同名のデバイスを持つどの機でも同じ
# プロファイルで回る。常に `--runner local`(同名のデバイスがリモートにもあり、--runner を付けないと
# リモートへ飛ぶ)。--align は持たない(Scripts/align.sh を先に)。
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$PWD"
FLEETEST="$ROOT/.build/debug/fleetest"

FORCE_REBUILD=0
RUN_IOS=1
RUN_ANDROID=1
IOS_MODE_ONLY=0
IOS_PROFILE="ios-inapp-boost"
SUTS=""

[ -x "$FLEETEST" ] || { echo "❌ $FLEETEST がありません(swift build --product fleetest)" >&2; exit 1; }

# --on <機械名>: 残りの引数ごと向こうの e2ez.sh へ渡して、その出力をそのまま流す
if [ "${1:-}" = "--on" ]; then
  MACHINE="${2:-}"
  [ -n "$MACHINE" ] || { echo "❌ --on には機械名が要ります(fleetest remote machines)" >&2; exit 2; }
  shift 2
  HOST=$("$FLEETEST" api remote-machines | python3 -c '
import json,sys
m=sys.argv[1]
for h in json.load(sys.stdin).get("hosts", []):
    if h.get("machine") == m: print(h["host"]); break' "$MACHINE")
  [ -n "$HOST" ] || { echo "❌ 登録簿に $MACHINE が無い(fleetest remote machines)" >&2; exit 2; }
  # ランナーのクローン(fleetest remote align が揃える場所)。dist/ は gitignore なので align で消えない
  REMOTE_CLONE="~/fleetest-runner/fleetest"
  echo "==> $MACHINE($HOST)で回す: Scripts/e2ez.sh $*"
  # ログイン shell(zsh -lc)で起こす = ~/.zprofile の PATH(fleetest-tools)と非対話 ssh の PATH 補正を兼ねる(-lc は ~/.zshrc を読まない)
  # キープアライブの値は Sources/FTRemote/SSHOptions.swift と同じ
  exec ssh -tt -o BatchMode=yes -o ServerAliveInterval=15 -o ServerAliveCountMax=4 "$HOST" "zsh -lc 'cd $REMOTE_CLONE && Scripts/e2ez.sh $*'"
fi

RECORD_FLAG="--set record=false"
BUILD_ONLY=0
SERVE_ONLY=0
for arg in "$@"; do
  case "$arg" in
    --rebuild) FORCE_REBUILD=1 ;;
    --record) RECORD_FLAG="" ;;
    --build-only) BUILD_ONLY=1 ;;
    --serve) SERVE_ONLY=1 ;;
    --ios) RUN_ANDROID=0 ;;
    --android) RUN_IOS=0 ;;
    --ios-inapp-boost) IOS_PROFILE="ios-inapp-boost"; IOS_MODE_ONLY=1 ;;
    --ios-xcuitest) IOS_PROFILE="ios-xcuitest"; IOS_MODE_ONLY=1 ;;
    --cmp|--flutter|--rn|--android-native|--ios-native) SUTS="$SUTS ${arg#--}" ;;
    *) echo "不明な引数: $arg" >&2; exit 2 ;;
  esac
done
[ -n "$SUTS" ] || SUTS="cmp flutter rn android-native ios-native"

# ── Web アプリのサーバー ──
WEB="$ROOT/E2EZWeb"
WEB_PID=""
WEB_LOG="$ROOT/.fleetest/e2ez-web.log"
web_stop() { [ -z "$WEB_PID" ] || kill "$WEB_PID" 2>/dev/null || true; WEB_PID=""; }
web_start() {
  mkdir -p "$ROOT/.fleetest"
  # 依存は lock が変わったときだけ入れ直す。dist は毎回作る(約1秒。古い画面のまま回さない)
  if [ ! -f "$WEB/node_modules/.package-lock.json" ] || [ "$WEB/package-lock.json" -nt "$WEB/node_modules/.package-lock.json" ]; then
    (cd "$WEB" && npm ci --silent)
  fi
  (cd "$WEB" && npm run build --silent)
  # 使われているポートのサーバーをそのまま使わない(別の版の画面を回して緑になる)
  local port
  for port in 18090 18091; do
    if nc -z 127.0.0.1 "$port" 2>/dev/null; then
      echo "❌ ポート $port は使用中です(lsof -nP -iTCP:$port -sTCP:LISTEN で確かめてください)" >&2; exit 1
    fi
  done
  (cd "$WEB" && exec node server/server.mjs) >"$WEB_LOG" 2>&1 &
  WEB_PID=$!
  local _
  for _ in $(seq 100); do
    if ! kill -0 "$WEB_PID" 2>/dev/null; then break; fi
    if curl -fsS http://127.0.0.1:18090/health >/dev/null 2>&1; then echo "==> Web アプリ: http://127.0.0.1:18090(記録 $WEB_LOG)"; return 0; fi
    sleep 0.1
  done
  echo "❌ Web アプリのサーバーが起きません:" >&2; cat "$WEB_LOG" >&2; web_stop; exit 1
}
if [ "$SERVE_ONLY" = 1 ]; then
  trap 'web_stop' EXIT
  trap 'web_stop; exit 130' INT TERM HUP
  web_start
  wait "$WEB_PID"
  exit
fi

# モードの指定は iOS だけを回す(Android にモードの選択肢は無い。理由は Scripts/e2e.sh の同じ箇所)
if [ "$IOS_MODE_ONLY" = 1 ] && [ "$RUN_IOS" = 0 ]; then
  echo "❌ --ios-inapp-boost / --ios-xcuitest と --android は併記できません(前者は iOS だけを回します)" >&2
  exit 2
fi
if [ "$IOS_MODE_ONLY" = 1 ]; then
  RUN_ANDROID=0
fi
# shellcheck source=e2e-scope.sh
. "$ROOT/Scripts/e2e-scope.sh"
require_runnable_scope

# 抑制は実際にデバイスを回すこの機械で(--on は上で向こうの e2ez.sh へ丸ごと渡しているので、ここは向こうで動く)。
# HUP = 手元の ssh -tt が切れたとき
# shellcheck source=crash-dialog.sh
. "$ROOT/Scripts/crash-dialog.sh"
# shellcheck source=job.sh
. "$ROOT/Scripts/job.sh"
trap '{ ! command -v sut_build_unlock >/dev/null || sut_build_unlock; }; web_stop; crash_dialog_restore; job_end' EXIT
trap '{ ! command -v sut_build_unlock >/dev/null || sut_build_unlock; }; web_stop; crash_dialog_restore; job_end; exit 130' INT TERM HUP
crash_dialog_suppress
# 配信を張ったままなら警告だけ出す(止めない。--on なら向こうの機械の配信ヘルパーを見る)
[ "$BUILD_ONLY" = 1 ] || python3 "$ROOT/Scripts/streaming_check.py"

# 全部成功した回だけ、そのモードのブリッジ入力の digest を記録する(Scripts/e2e.sh と同じ仕組み。印は
# `.fleetest/<bridge>-e2ez-verified` で E2E の印とは別。--on で回した回は向こうのクローンに残る)。
# **警告は in-app の印にだけ出す**(Scripts/e2ex.sh と同じ方針。XCUITest だけの赤が残ると全部成功が条件の印が
# 更新されず、警告が鳴りっぱなしになる)。
# XCUITest のブリッジの検証は E2E の `--ios-xcuitest` の印が担う
bridge_digest() { "$FLEETEST" api bridge-sources --bridge "$1" --digest 2>/dev/null; }
bridge_marker() { echo "$ROOT/.fleetest/$1-e2ez-verified"; }
# ブリッジ名(モード名とは別の語彙。プロファイル ios-inapp-boost → inapp、ios-xcuitest → xcuitest)
RUN_MODE=inapp
if [ "$IOS_PROFILE" = "ios-xcuitest" ]; then RUN_MODE=xcuitest; fi
BRIDGE_STALE=""
if [ "$RUN_IOS" = 1 ] && [ "$RUN_MODE" = xcuitest ]; then
  CURRENT_DIGEST="$(bridge_digest inapp)"
  if [ -n "$CURRENT_DIGEST" ] && [ "$CURRENT_DIGEST" != "$(cat "$(bridge_marker inapp)" 2>/dev/null)" ]; then
    BRIDGE_STALE=1
    echo "⚠️ in-app ブリッジの入力が、最後に E2EZ を全部通した状態から変わっています(この実行は XCUITest だけ)。"
    echo "   → Scripts/e2ez.sh を回してください"
  fi
fi


# needs_rebuild / record_sdk(SUT を作り直すかの判定。ソースの mtime と外部 SDK の版)
. "$ROOT/Scripts/sut-rebuild.sh"

FAILED=0
# iOS のプロファイルを1本も回さなかった実行(--android-native だけ等)は印を書かない(回していない経路を検証済みと言い張らない)。
NO_IOS_RUN=1
# 印を止める赤があったか。赤が全部 Scripts/mark_exclusions.py の表の行なら FAILED だけ立てて印は止めない(regress.py・e2ex.sh と共有)
MARK_BLOCKED=0
# ${RESULTS} と括る: bash 3.2 は $RESULTS の直後の絵文字の先頭バイトを変数名に含めて unbound で落ちる
RESULTS=""
run_profile() {  # $1 = プロジェクト名, $2 = プロファイル名
  if [ "$BUILD_ONLY" = 1 ]; then return 0; fi
  sut_build_unlock  # run は自分で dispatch.lock を取る(sut-rebuild.sh)
  echo ""
  echo "═══ $1 / $2 ═══"
  if [ "$2" = "$IOS_PROFILE" ]; then NO_IOS_RUN=0; fi
  local started excluded
  started=$(date +%s)
  if "$FLEETEST" run --project "$1" --profile "$2" --runner local $RECORD_FLAG; then
    RESULTS="${RESULTS}✅ $1 / $2
"
  elif excluded=$(python3 "$ROOT/Scripts/mark_exclusions.py" "$1" "$2" "$started"); then
    RESULTS="${RESULTS}❌ $1 / $2(赤は印の条件から外した分だけ:
${excluded})
"
    FAILED=1
  else
    RESULTS="${RESULTS}❌ $1 / $2
"
    FAILED=1
    MARK_BLOCKED=1
  fi
}

# $1 = SUT ディレクトリ, $2 = プロジェクト, $3 = iOS 成果物(空 = iOS 無し), $4 = Android 成果物(空 = Android 無し),
# $5 = iOS の監視ソース(空白区切り), $6 = Android の監視ソース(空白区切り)
run_sut() {
  local app="$ROOT/$1" project="$2" ios_art="$3" android_art="$4"
  local ios_src="" android_src="" s
  for s in $5; do ios_src="$ios_src $app/$s"; done
  for s in $6; do android_src="$android_src $app/$s"; done
  # 監視ソースの一覧は空白を含まない固定の語なので、未クォートの展開で語に分ける
  if [ "$RUN_IOS" = 1 ] && [ -n "$ios_art" ] && needs_rebuild "$app/$ios_art" $ios_src; then
    echo "==> $1(iOS Simulator)を再ビルドします"
    sut_build_lock && "$app/scripts/build-ios.sh"
    record_sdk "$app/$ios_art"
  fi
  if [ "$RUN_ANDROID" = 1 ] && [ -n "$android_art" ] && needs_rebuild "$app/$android_art" $android_src; then
    echo "==> $1(Android)を再ビルドします"
    sut_build_lock && "$app/scripts/build-android.sh"
    record_sdk "$app/$android_art"
  fi
  if [ "$RUN_IOS" = 1 ] && [ -n "$ios_art" ]; then
    run_profile "$project" "$IOS_PROFILE"
  fi
  if [ "$RUN_ANDROID" = 1 ] && [ -n "$android_art" ]; then
    run_profile "$project" "android"
  fi
}

# ジョブの予定の行(Scripts/job.sh)。**下の run_sut の呼び方と同じ規則**(SUT ごとに回す OS)
job_rows() {
  local sut
  for sut in $SUTS; do
    case "$sut" in
      cmp|flutter|rn)
        [ "$RUN_IOS" = 1 ] && echo "E2EZ-$(sut_suffix "$sut"):$IOS_PROFILE"
        [ "$RUN_ANDROID" = 1 ] && echo "E2EZ-$(sut_suffix "$sut"):android" ;;
      android-native) [ "$RUN_ANDROID" = 1 ] && echo "E2EZ-Android:android" ;;
      ios-native) [ "$RUN_IOS" = 1 ] && echo "E2EZ-iOS:$IOS_PROFILE" ;;
    esac
  done
  return 0
}
sut_suffix() { case "$1" in cmp) echo CMP ;; flutter) echo Flutter ;; rn) echo RN ;; esac; }
if [ "$BUILD_ONLY" = 0 ]; then
  web_start
  # shellcheck disable=SC2046  # 行は空白を含まない project:profile
  job_begin E2EZ $(job_rows)
fi

for sut in $SUTS; do
  case "$sut" in
    cmp)
      run_sut E2EZAppCMP E2EZ-CMP dist/ios-simulator/FTE2EZ.app dist/android/ft-e2ez-debug.apk \
        "composeApp/src iosApp/iosApp iosApp/iosApp.xcodeproj/project.xcproj composeApp/build.gradle.kts gradle/libs.versions.toml gradle/wrapper/gradle-wrapper.properties settings.gradle.kts build.gradle.kts" \
        "composeApp/src composeApp/build.gradle.kts gradle/libs.versions.toml gradle/wrapper/gradle-wrapper.properties settings.gradle.kts build.gradle.kts" ;;
    flutter)
      run_sut E2EZAppFlutter E2EZ-Flutter dist/ios-simulator/FTE2EZFlutter.app dist/android/ft-e2ez-flutter-debug.apk \
        "lib ios/Runner pubspec.yaml pubspec.lock" "lib android/app pubspec.yaml pubspec.lock android/settings.gradle.kts android/build.gradle.kts android/gradle/wrapper/gradle-wrapper.properties" ;;
    rn)
      run_sut E2EZAppRN E2EZ-RN dist/ios-simulator/FTE2EZRN.app dist/android/ft-e2ez-rn-release.apk \
        "src App.tsx index.js package.json package-lock.json ios/FTE2EZRN ios/Podfile.lock" "src App.tsx index.js package.json package-lock.json android/app/src android/app/build.gradle android/build.gradle android/settings.gradle android/gradle/wrapper/gradle-wrapper.properties" ;;
    android-native)
      run_sut E2EZAppAndroid E2EZ-Android "" dist/android/ft-e2ez-android-debug.apk "" "app/src app/build.gradle.kts gradle/libs.versions.toml gradle/wrapper/gradle-wrapper.properties settings.gradle.kts build.gradle.kts" ;;
    ios-native)
      run_sut E2EZAppIOS E2EZ-iOS dist/ios-simulator/FTE2EZIOS.app "" "Sources FTE2EZIOS.xcodeproj/project.xcproj" "" ;;
  esac
done

if [ "$BUILD_ONLY" = 1 ]; then
  echo "✅ SUT の鮮度の確認とビルドを終えました(--build-only)"
  exit 0
fi

echo ""
printf '%s' "$RESULTS"
if [ "$FAILED" = 0 ]; then
  echo "✅ E2EZ 全て成功"
else
  echo "❌ E2EZ に失敗があります(レポート: TestProjects/E2EZ-*/reports/)"
fi
# **印を更新するのは全部成功したときだけ**(失敗したまま更新すると「検証済み」と言い張る装置になる)。例外は赤が全部
# Scripts/mark_exclusions.py の表の行のときだけ(上の RESULTS で名指し済み・終了コードは赤のまま)。
# `[ … ] && { … }` の形にしない(偽のとき終了ステータス 1 を残す。Scripts/e2e.sh の末尾と同じ理由)
if [ "$MARK_BLOCKED" = 0 ] && [ "$RUN_IOS" = 1 ] && [ "${NO_IOS_RUN:-0}" = 0 ]; then
  MARKER="$(bridge_marker "$RUN_MODE")"
  mkdir -p "$(dirname "$MARKER")"
  bridge_digest "$RUN_MODE" > "$MARKER"
  echo "→ E2EZ の $RUN_MODE 経路を検証済みとして記録しました($MARKER)"
fi
if [ -n "$BRIDGE_STALE" ]; then
  echo "⚠️ E2EZ の inapp 経路は未検証のままです(Scripts/e2ez.sh)"
fi
exit "$FAILED"
