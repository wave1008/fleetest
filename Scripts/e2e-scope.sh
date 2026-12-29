# E2E 系スクリプト(e2e / e2ex / e2ey / e2ez)の絞り込みの検査(source して使う)。
# 使う変数: RUN_IOS・RUN_ANDROID・SUTS。引数の解釈とモード指定(iOS だけにする)の後、ビルド・デバイス・監視に触る前に呼ぶ。
# 1本も回さない組み合わせを通すと、FAILED が 0 のまま「✅ 全て成功」と exit 0 で終わる(--build-only も何もビルドせず ✅ になる)
require_runnable_scope() {
  local sut
  for sut in $SUTS; do
    case "$sut" in
      ios-native) if [ "$RUN_IOS" = 1 ]; then return 0; fi ;;
      android-native) if [ "$RUN_ANDROID" = 1 ]; then return 0; fi ;;
      *) if [ "$RUN_IOS" = 1 ] || [ "$RUN_ANDROID" = 1 ]; then return 0; fi ;;
    esac
  done
  echo "❌ この引数の組み合わせでは1本も回りません(iOS=$RUN_IOS Android=$RUN_ANDROID SUT:$(printf ' %s' $SUTS))。" >&2
  echo "   --ios は iOS だけ・--android は Android だけの指定です(併記すると両方外れます。両方回すなら付けません)。" >&2
  echo "   --ios-native は iOS、--android-native は Android でしか動かず、--ios-inapp-boost / --ios-xcuitest は iOS だけを回します" >&2
  exit 2
}
