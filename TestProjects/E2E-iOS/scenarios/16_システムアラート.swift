// **OS の権限アラートはシナリオ自身で操作できる**ことの回帰。
//
// witness は E2EAppIOS の `#btn_request_photos`(写真ライブラリの権限)。SpringBoard が
// 別プロセスで出すアラートなので **in-app の木には載らず**、fallback(XCUITest の
// springboard 参照セッション)経由でだけ見える。ここが壊れると、権限アラートを自分で
// 操作するシナリオが1本も書けなくなる。
//
// **ATT ではなく写真**なのは、ATT が `simctl privacy` に該当サービスを持たず**一度答えると
// 再現できない**ため。写真は `clearAppData()`(内部で `simctl privacy reset all` を撃つ)で
// 何度でも再武装できるので回帰として回せる。覆いの性質は同じ。
//
// **この台は「覆われている間に背面を操作させない」ことは検証していない**(それは今日の
// ツールでは実現できていない。_disabled/94_システムアラート が現状を再現する陽性対照)。

import FTDSL

@TestClass(platform: "ios")
class システムアラートの操作 {

    @Test("権限アラートは fallback 経由で見えて操作できる")
    func S0010() {
        scenario {
            scene(1, "写真の権限アラートを出す") {
                condition {
                    // 権限は**データコンテナの外**(デバイスの TCC.db)にあるので、
                    // これが無いと2回目以降の実行ではアラートが出ない
                    clearAppData()
                    launchApp()
                    tap("#nav_diagnostics", scroll: .down)
                    select("#txt_photos_result").textIs("photos=none")
                }.action {
                    tap("#btn_request_photos")
                }.expectation {
                    // in-app の木には載らない = fallback で解決できていること。
                    // アラートを出す時機は OS(SpringBoard)が決める = アプリにもツールにも縮められない。
                    // 負荷下の M1mini で 5 秒以内に出ない赤が 2 回あった(読みは速く、アラートがまだ無い)
                    exist("許可しない", waitSeconds: 15)
                }
            }
            scene(2, "閉じればアプリの操作に戻れる") {
                action {
                    tap("許可しない")
                }.expectation {
                    select("#txt_photos_result").textIs("photos=denied")
                    exist("#btn_freeze_3s")
                }
            }
        }
    }

    /// `iosAlertHandler` の正常系: 予告した権限アラートが自動で押され、背面の操作が続行する。
    /// 陽性対照(登録があるのに押せず止まる側)は _disabled/94。
    /// **登録の消費も観測する**(`times: 1`): 発火後の scene 2 は監視が解除された状態で普通に動く
    @Test("予告したアラートは自動で閉じられ、操作が続行する")
    func S0020() {
        scenario {
            scene(1, "予告してからアラートが出る操作をする") {
                condition {
                    iosAlertHandler(alert: "*写真ライブラリ*", button: "許可しない", times: 1)
                    clearAppData()
                    launchApp()
                    tap("#nav_diagnostics", scroll: .down)
                }.action {
                    tap("#btn_request_photos")
                    // アラートが被さったまま背面を撃つ。登録が無ければ system-ui-covered で
                    // 止まる形(94 と同じ)だが、登録があるので自動で閉じてから通る
                    tap("#btn_freeze_3s")
                }.expectation {
                    select("#txt_photos_result").textIs("photos=denied")
                }
            }
            scene(2, "発火後(監視解除後)も普通に操作できる") {
                action {
                    tap("#btn_back")
                }.expectation {
                    // ホームは先頭へ戻るので #nav_diagnostics は折り返しの下(木には居るが見えない)。
                    // テキストの可視性検証が有効な run(fmTextVisibilityCheck / ocrTextVisibilityCheck)では見えない一致は通らないため、送ってから確かめる
                    exist("#nav_diagnostics", scroll: .down)
                }
            }
        }
    }

    /// 1回の登録(既定 = 2枚まで)が、アプリを消して起動し直した後の2枚目も閉じること。
    /// 押した直後の閉じる途中のアラートを2枚目と数えると、2枚目が閉じられずに落ちる
    @Test("1つの登録が2枚目のアラートも閉じる")
    func S0030() {
        scenario {
            scene(1, "1枚目を閉じる") {
                condition {
                    iosAlertHandler(alert: "*写真ライブラリ*", button: "許可しない")
                    clearAppData()
                    launchApp()
                    tap("#nav_diagnostics", scroll: .down)
                }.action {
                    tap("#btn_request_photos")
                    tap("#btn_freeze_3s")
                }.expectation {
                    select("#txt_photos_result").textIs("photos=denied")
                }
            }
            scene(2, "権限を戻して出し直した2枚目も、登録し直さずに閉じる") {
                condition {
                    clearAppData()
                    launchApp()
                    tap("#nav_diagnostics", scroll: .down)
                }.action {
                    tap("#btn_request_photos")
                    tap("#btn_freeze_3s")
                }.expectation {
                    select("#txt_photos_result").textIs("photos=denied")
                }
            }
        }
    }

    /// 登録が残っている間、アラートのボタンと裏のアプリの要素が同じセレクタに当たるとき、押すのはアラートの側であること。
    /// 裏の `#btn_allow`(ラベル「許可」)が押されると result=allow になる(アプリの木で先に解けるため裏を押して成功していた)
    @Test("アラートと裏のアプリの両方に当たるセレクタはアラートの側を押す")
    func S0040() {
        scenario {
            scene(1, "同名の要素がある画面にいる間にアラートを出す") {
                condition {
                    iosAlertHandler(alert: "*この題名のアラートは出ない*", button: "閉じる")
                    clearAppData()
                    launchApp()
                    tap("#nav_diagnostics", scroll: .down)
                    // 3 秒後に写真の権限を要求する。その間に「許可」のある画面へ移る
                    tap("#btn_photos_then_unlock", scroll: .down)
                    tap("#btn_back")
                    tap("#nav_selector", scroll: .down)
                }.expectation {
                    exist("許可しない", waitSeconds: 15)
                }
            }
            scene(2, "押したのはアラートのボタンで、裏の要素は押されていない") {
                action {
                    tap(".button&&*許可*")
                }.expectation {
                    select("result=*").textIs("result=-")
                }
            }
            scene(3, "アラートが閉じた後の同じセレクタは、アプリの側を押す") {
                action {
                    tap(".button&&*許可*")
                }.expectation {
                    select("result=*").textIs("result=allow")
                }
            }
        }
    }
}
