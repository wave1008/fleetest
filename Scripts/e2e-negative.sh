#!/usr/bin/env bash
#
# 陽性対照(期待赤)スイート。緑の run では1度も通らない経路(検知・門・クラッシュの記録)を、
# _disabled/ の陽性対照で強制的に通し、**落ちた場所と理由まで**期待値と突き合わせる。
# 期待値は Scripts/negative-controls.json、判定は Scripts/negative_controls_judge.py。
# **既定では回さない**(e2e.sh も呼ばない)。全シナリオが ✅ だった対照は Scripts/verification_watch.py へ記録し、
# その対照が見ているソース(表の watches)が変わったら e2e.sh の終わりで回すことを推奨する。回すのは指示があるときだけ。
# 指紋照合(heal-verify.sh)と FM 経路(fm-verify.sh)の検証は別に回す(同じく推奨だけ)。
#
# 判定は3値: ✅ 期待どおり / ❌ 緑になった・別の場所や理由で落ちた / ⚠️ 未検証(FM が使えない・既知の見逃し)。
# **⚠️ は合否を変えない**が、何を確かめていないかを必ず出す。exit は ❌ が1つでもあれば 1。
#
# 実行は Scripts/negative_controls_dispatch.py(機械ごとに1レーン。手元 + `fleetest remote machines list` の enabled のホストへ
# `fleetest run --runner <機> --device <台>` で配り、各レーンは取れる未着手の単位のうち見込み所要の長いものを取る)。
# 手元だけの単位 = heal-verify.sh。fm-verify.sh は ios-fm に enabled の台がある機械のレーンが `--runner <機>` で起こす。同じ機械へ配る対照のうち
# 表の batch が false でなく resetPhotos・slow・split も無いものは1回の run にまとめ、split の対照は scenarios のキーごとに別のレーンへ配る。
# このスクリプトは選択・_disabled/ の出し入れ・手元の
# クラッシュダイアログ・判定・記録を持つ。リモートが1台でもアラインの食い違いがあれば走らせずに止める(Scripts/align.sh <機>)。
# 単位ごとの全出力は .fleetest/negative/<日時>/ のログへ、画面は単位の開始・終了の1行ずつ。
# **回している間は作業ツリー(Scripts も)を変えない** —— 道具の中身の要約が変わり、リモートが以後の配りを断る(配れなかったレーンは閉じる)。
#
# 使い方:
#   Scripts/e2e-negative.sh                  # 両 OS・リモートも使う
#   Scripts/e2e-negative.sh --ios            # OS を絞る(--android も同様)
#   Scripts/e2e-negative.sh --project E2E-iOS   # プロジェクトを絞る(併記可)
#   Scripts/e2e-negative.sh --local-only     # 手元だけで回す(リモートを見ない)
#   Scripts/e2e-negative.sh --ios-device "<名前>" --android-device "<名前>"   # 手元のレーンの台を変える
#   Scripts/e2e-negative.sh --with-slow      # 表で "slow": true の対照も回す(出力の途切れの打ち切り = 約 8 分。既定は回さない)
#   Scripts/e2e-negative.sh --project E2E-iOS --file 97_入力欄でないrefへのtype.swift   # 対照のファイル名で絞る(併記可。推奨の出た対照だけ回す)
#   Scripts/e2e-negative.sh --exclude-machine M1Max   # この回だけ機械を外す(繰り返し可。登録簿は書き換えない = 環境 FT_EXCLUDE_MACHINES で子へ渡す)
#   Scripts/e2e-negative.sh --dry-run ...    # デバイスにも ssh にも触らず、レーン・台・各レーンが取りうる単位だけ出す
# 自己修復(heal-verify.sh)と FM 経路(fm-verify.sh)は、Scripts/verification_watch.py stale に出ている(見ているソースが前回 ✅ から
# 変わった・未記録)ときだけ同じ回の手元のレーンに入る。--with-heal / --with-fm で必ず入れ、--no-heal / --no-fm で外す(iOS を回さない回は入らない)。
#
# 台は対照のプロファイルの devices のうち enabled・kind != physical で、machine がそのレーンの機械に一致する最初の台。
# 写真の権限アラートは台に残るので、resetPhotos の対照は前後に補助シナリオ(そのレーンの機械・同じ台)と ssh 越しの simctl privacy reset で閉じる(順序の理由は表の _comment)。
# heal-verify.sh / fm-verify.sh を別に2本起こさない(どれも _disabled/ のシナリオを出し入れし、dispatch.lock を使う)。
# E2E 実行中にこのスクリプトを回さない(シナリオのビルドが走る)。
set -uo pipefail

cd "$(dirname "$0")/.."
ROOT="$PWD"
# _disabled/ の出し入れで run ごとにシナリオの実行ファイルがビルドし直される = 毎回コールドの OCR モデルの
# コンパイル(35〜42 秒)を最初のシナリオの前に待たない(ScenarioHost.waitsForOCRModelCompile)
export FT_OCR_COMPILE_WAIT=off
FLEETEST="$ROOT/.build/debug/fleetest"
TABLE="$ROOT/Scripts/negative-controls.json"
RUN_IOS=1
RUN_ANDROID=1
PROJECTS=()
FILES=()
IOS_DEVICE=""
ANDROID_DEVICE=""
WITH_SLOW=0
LOCAL_ONLY=0
DRY_RUN=0
WITH_HEAL=auto   # auto = verification_watch.py stale に出ているときだけ
WITH_FM=auto
EXCLUDE_MACHINES=()

while [ $# -gt 0 ]; do
  case "$1" in
    --ios) RUN_ANDROID=0; shift ;;
    --android) RUN_IOS=0; shift ;;
    --project) PROJECTS+=("$2"); shift 2 ;;
    --file) FILES+=("$2"); shift 2 ;;
    --ios-device) IOS_DEVICE="$2"; shift 2 ;;
    --android-device) ANDROID_DEVICE="$2"; shift 2 ;;
    --with-slow) WITH_SLOW=1; shift ;;
    --local-only) LOCAL_ONLY=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    --exclude-machine) EXCLUDE_MACHINES+=("$2"); shift 2 ;;
    --with-heal) WITH_HEAL=yes; shift ;;
    --no-heal) WITH_HEAL=no; shift ;;
    --with-fm) WITH_FM=yes; shift ;;
    --no-fm) WITH_FM=no; shift ;;
    *) echo "不明な引数: $1" >&2; exit 2 ;;
  esac
done
if [ ${#EXCLUDE_MACHINES[@]} -gt 0 ]; then
  # 既に環境で外している分に足す(regress.py --negative から来た回は親が立てている)
  FT_EXCLUDE_MACHINES="$(IFS=,; echo "${FT_EXCLUDE_MACHINES:+$FT_EXCLUDE_MACHINES,}${EXCLUDE_MACHINES[*]}")"
  export FT_EXCLUDE_MACHINES
fi

[ -x "$FLEETEST" ] || { echo "❌ $FLEETEST がありません(swift build --product fleetest)" >&2; exit 1; }

# 回す対照の一覧: "<添字>\t<project>\t<file>\t<profile>\t<os>\t<class>\t<resetPhotos の bundle か ->"
SELECTED="$(RUN_IOS=$RUN_IOS RUN_ANDROID=$RUN_ANDROID PROJECTS="${PROJECTS[*]:-}" FILES="${FILES[*]:-}" WITH_SLOW=$WITH_SLOW python3 - "$TABLE" <<'PY'
import json, os, sys
t = json.load(open(sys.argv[1]))["controls"]
projects = set(os.environ["PROJECTS"].split()) if os.environ["PROJECTS"] else None
files = set(os.environ["FILES"].split()) if os.environ["FILES"] else None
for i, c in enumerate(t):
    # --file で名指しした対照は slow でも回す(名指し = 回す意思)
    if c.get("slow") and os.environ["WITH_SLOW"] != "1" and not (files and c["file"] in files): continue
    if files and c["file"] not in files: continue
    if c["os"] == "ios" and os.environ["RUN_IOS"] != "1": continue
    if c["os"] == "android" and os.environ["RUN_ANDROID"] != "1": continue
    if projects and c["project"] not in projects: continue
    print("\t".join([str(i), c["project"], c["file"], c["profile"], c["os"], c["class"], c.get("resetPhotos", "-")]))
PY
)"
[ -n "$SELECTED" ] || { echo "回す陽性対照がありません(絞り込みを確かめる)" >&2; exit 2; }

# heal-verify / fm-verify を同じ回に入れるか(iOS を回す回だけ。auto = 見ているソースが変わった・未記録のとき)
STALE="$(python3 "$ROOT/Scripts/verification_watch.py" stale 2>/dev/null || true)"
decide() {  # $1 = yes|no|auto, $2 = unit
  case "$1" in yes) echo 1 ;; no) echo 0 ;; *) printf '%s\n' "$STALE" | awk -F'\t' -v u="$2" '$1==u{f=1} END{print f?1:0}' ;; esac
}
HEAL_ON=0; FM_ON=0
if [ "$RUN_IOS" = 1 ]; then HEAL_ON="$(decide "$WITH_HEAL" heal-verify)"; FM_ON="$(decide "$WITH_FM" fm-verify)"; fi

LOG_DIR="$ROOT/.fleetest/negative/$(date +%Y%m%d-%H%M%S)"
PLAN="$(mktemp -t e2e-negative-plan)"
SUMMARY="$(mktemp -t e2e-negative-summary)"
SELECTED_FILE="$(mktemp -t e2e-negative-selected)"
RESULT="$(mktemp -t e2e-negative-result)"
printf '%s\n' "$SELECTED" > "$SELECTED_FILE"
DISPATCH=("$ROOT/Scripts/negative_controls_dispatch.py" --table "$TABLE" --selected "$SELECTED_FILE" --plan "$PLAN"
  --result "$RESULT" --log-dir "$LOG_DIR" --ios-device "$IOS_DEVICE" --android-device "$ANDROID_DEVICE")
[ "$LOCAL_ONLY" = 1 ] && DISPATCH+=(--local-only)
[ "$HEAL_ON" = 1 ] && DISPATCH+=(--with-heal)
[ "$FM_ON" = 1 ] && DISPATCH+=(--with-fm)
[ "$RUN_IOS" = 0 ] && DISPATCH+=(--no-ios)

if [ "$DRY_RUN" = 1 ]; then
  echo "heal-verify: $([ "$HEAL_ON" = 1 ] && echo 入る || echo 入らない) / fm-verify: $([ "$FM_ON" = 1 ] && echo 入る || echo 入らない)"
  python3 "${DISPATCH[@]}" --dry-run
  STATUS=$?
  rm -f "$PLAN" "$SUMMARY" "$SELECTED_FILE" "$RESULT"
  exit "$STATUS"
fi

# 出したファイルを必ず _disabled/ へ戻す(途中で落ちても)
STAGED=()
unstage() {
  local s p f d
  for s in "${STAGED[@]+"${STAGED[@]}"}"; do
    p="${s%%$'\t'*}"; f="${s#*$'\t'}"
    d="$ROOT/TestProjects/$p/scenarios"
    [ -f "$d/$f" ] && mv "$d/$f" "$d/_disabled/$f"
  done
  STAGED=()
  return 0
}
restore() { unstage; rm -f "$PLAN" "$SUMMARY" "$SELECTED_FILE" "$RESULT"; return 0; }
# 実行段へ中断を1回だけ伝え、終わるのを待ってから戻す(実行段が子の後始末を終える前に _disabled/ へ戻さない)
DISPATCH_PID=""
on_signal() {
  if [ -n "$DISPATCH_PID" ]; then kill -INT "$DISPATCH_PID" 2>/dev/null; wait "$DISPATCH_PID" 2>/dev/null; fi
  restore; crash_dialog_restore; exit 130
}
# クラッシュの対照が SUT を落とすたびに問題レポーターが出るので止める(e2e.sh から呼ばれても保持者の数で入れ子になる)。
# リモートのレーンはディスパッチ段が ssh 越しに保持者を立てる
# shellcheck source=crash-dialog.sh
. "$ROOT/Scripts/crash-dialog.sh"
trap 'restore; crash_dialog_restore' EXIT
trap on_signal INT TERM HUP
crash_dialog_suppress

# アラートを閉じる補助シナリオ(表の photosAlertCleanup)。resetPhotos を持つ対照があるときだけ出す
CLEANUP_PROJECT="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["photosAlertCleanup"]["project"])' "$TABLE")"
CLEANUP_FILE="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["photosAlertCleanup"]["file"])' "$TABLE")"
STAGE_LIST="$(printf '%s\n' "$SELECTED" | awk -F'\t' '{print $2"\t"$3}')"
if printf '%s\n' "$SELECTED" | awk -F'\t' '$7!="-"{f=1} END{exit !f}'; then
  STAGE_LIST="$STAGE_LIST"$'\n'"$CLEANUP_PROJECT"$'\t'"$CLEANUP_FILE"
fi

while IFS=$'\t' read -r p f; do
  d="$ROOT/TestProjects/$p/scenarios"
  [ -f "$d/$f" ] && continue   # 同じファイルを複数の対照が使う(OS 違い)
  [ -f "$d/_disabled/$f" ] || { echo "❌ $d/_disabled/$f がありません" >&2; exit 1; }
  mv "$d/_disabled/$f" "$d/$f"
  STAGED+=("$p"$'\t'"$f")
done <<< "$STAGE_LIST"

echo "ログ: $LOG_DIR"
python3 "${DISPATCH[@]}" &
DISPATCH_PID=$!
wait "$DISPATCH_PID"
DISPATCH_STATUS=$?
DISPATCH_PID=""
[ "$DISPATCH_STATUS" = 0 ] || exit "$DISPATCH_STATUS"
unstage   # 判定が読む PLAN・SUMMARY は残し、シナリオの配置だけ戻す

echo ""
echo "═══ 陽性対照の判定 ═══"
python3 "$ROOT/Scripts/negative_controls_judge.py" "$TABLE" "$PLAN" "$SUMMARY"
STATUS=$?

# 全シナリオが ✅ の対照だけを記録する(⚠️ 未検証・❌ を含む対照は記録しない = 次も推奨に残る)
PASSED_UNITS="$(python3 - "$TABLE" "$SUMMARY" <<'PY'
import json, sys
controls = json.load(open(sys.argv[1]))["controls"]
for i in json.load(open(sys.argv[2])).get("passed", []):
    c = controls[i]
    print(f"negative:{c['project']}/{c['profile']}/{c['file']}")
PY
)"
if [ -n "$PASSED_UNITS" ]; then
  # shellcheck disable=SC2086
  python3 "$ROOT/Scripts/verification_watch.py" record $PASSED_UNITS \
    || echo "⚠️ 陽性対照の ✅ を記録できなかった(次の e2e.sh でも推奨が出る)" >&2
fi

# heal-verify / fm-verify の結果(各スクリプトが自分で ✅ を記録する)。失敗は全体の exit に入る
python3 - "$RESULT" <<'PY'
import json, sys
aux = json.load(open(sys.argv[1]))
for kind, name in (("heal", "heal-verify(自己修復=指紋照合)"), ("fm", "fm-verify(FM 経路)")):
    r = aux.get(kind)
    if not r:
        continue
    print(f"\n═══ {name}: exit {r['exit']} ═══")
    for line in r["summary"]:
        print(line)
    print(f"ログ: {r['log']}")
sys.exit(1 if any(r["exit"] != 0 for r in aux.values()) else 0)
PY
[ "$?" = 0 ] || STATUS=1
restore

[ "$STATUS" = 0 ] && echo "✅ 陽性対照は期待どおりに落ちています(⚠️ は未検証)" || echo "❌ 陽性対照に期待と違うものがあります(または heal-verify / fm-verify が失敗)"
exit "$STATUS"
