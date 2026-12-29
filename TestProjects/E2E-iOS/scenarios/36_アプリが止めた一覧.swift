// 36_アプリが止めた一覧.swift
// アプリがスクロールを止めた一覧(`isScrollEnabled = false`)を、ツールが送ってしまわないこと。
// 人の指では動かない一覧を送ると、人が届かない行を見つけて押し、緑になる。
// 対象は飛び越し画面(E2EAppIOS)。見えている行だけが木に載るので、先頭の行が居る = 動いていない。

import FTDSL

@TestClass(platform: "ios")
class アプリが止めた一覧を送らないこと {

    @Test("止めた一覧は送れず、戻すと送れる")
    func S0010() {
        scenario {
            scene(1, "止めている間は動かない") {
                condition {
                    launchApp()
                    tap("#nav_diagnostics", scroll: .down)
                    tap("#btn_open_jump", scroll: .down)
                    exist("#jrow_01", scroll: .noScroll)
                    tap("#btn_hold_scroll")
                }.action {
                    scrollDown()
                }.expectation {
                    exist("#jrow_01", scroll: .noScroll)
                    notExist("#jrow_12", scroll: .down)
                }
            }
            scene(2, "戻すと送れる(同じ送りが効くことの対照)") {
                action {
                    tap("#btn_hold_scroll")
                }.expectation {
                    exist("#jrow_12", scroll: .down)
                    notExist("#jrow_01")
                }
            }
        }
    }
}
