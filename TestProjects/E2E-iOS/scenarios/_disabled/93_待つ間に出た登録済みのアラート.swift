// **陽性対照(緑 + 注記 waited-for-system-ui が正解)**。緑の run ではまず通らない経路を強制的に通す台なので、
// 通常実行に載せる `scenarios/` 直下には置かない。
//
// 守っているもの: ツールが対象を待った後(ここでは有効待ち)の指で触る操作は、撃つ直前にシステムアラートを1回聞き、
// 登録(iosAlertHandler)のアラートが前面なら閉じてから、要素を引き直して撃つ(`StepExecutor.recheckSystemUIAfterToolWait`・DR-298)。
//
// 形: `#btn_photos_then_unlock` が `#btn_late_target` を 6 秒止め、3 秒後に写真の権限アラートを出す(前の手の後始末が
// 負荷で伸びても、次の tap の開始の確認がアラートより先に済む余裕。1.5 秒では3回中1回アラートが先に出た = OI-166)。
// `tap("#btn_late_target")` は開始の確認ではアラートを見ず(まだ出ていない)、有効になるのを待つ間に覆われる。
// **待ちの中で閉じるのはアプリ内の割り込み(irregularHandler)だけ**なので、システムアラートは待ちの後の確かめまで残る。
//
// 期待する結果: 緑。注記 `waited-for-enabled` と `waited-for-system-ui` があり、`system-alert-retried` が無い。
// `#txt_late_target` が `late=tapped`、写真の結果が `photos=denied`(登録のボタンで閉じた)。
// **`system-alert-retried` があれば待ちの後の確かめが効いていない**(撃って断られ、撃ち直しで閉じた。注記は2つとも付くので
// それだけでは見分けられない)。**見分けられない崩れ**: アラートが開始の確認より前に出ると、開始の確認が閉じても注記は同じになる
// (注記では見分けられない。SUT の秒数の並び = E2EAppIOS の診断画面の 6 秒・3 秒を変えるときは崩さない)。
// 届けずに断られたタップの撃ち直し(`system-alert-retried`)は、撃つ前のどの確認でも閉じられなかったアラートに `/tap` が断られたとき
// (最後の確認の後に出た・確認がアラートを読めなかった等)に起きる。毎回起こせないので単体テストで守る(DR-305)。
//
// 回し方: Scripts/e2e-negative.sh --project E2E-iOS --file 93_待つ間に出た登録済みのアラート.swift

import FTDSL

@TestClass(platform: "ios")
class 待つ間に出た登録済みのアラート {

    @Test("有効になるのを待つ間に出た登録済みのアラートは撃つ前に閉じる")
    func S0010() {
        scenario {
            scene(1, "有効になるのを待つ間に権限アラートが出る") {
                condition {
                    iosAlertHandler(alert: "*写真ライブラリ*", button: "許可しない")
                    clearAppData()
                    launchApp()
                    tap("#nav_diagnostics", scroll: .down)
                }.action {
                    tap("#btn_photos_then_unlock", scroll: .down)
                    tap("#btn_late_target", waitSeconds: 10, scroll: .down)
                }.expectation {
                    select("#txt_late_target").textIs("late=tapped")
                    select("#txt_photos_result").textIs("photos=denied")
                }
            }
        }
    }
}
