// 90_noScrollで一覧の外の行.swift(陽性対照・期待は赤)
// 半分のシートを出したまま、背面の一覧の窓の外に残った行(iPhone では #row_main_07 が一覧 (0,192 402x291) の外 (0,584) に報告される)を
// `scroll: .noScroll` で押すと、容器の外の行を引き戻す払いを送らずに断る(DR-332)。直す前は一覧を送って押し緑になった。
// 期待は Scripts/negative-controls.json。inapp-boost モードで回す

import FTDSL

@TestClass
class noScrollで一覧の外の行を押さない {

    @Test("半分のシートの裏で一覧の外の行を noScroll で押す")
    func S0010() {
        scenario {
            scene(1, "シートを半分に開く") {
                condition {
                    launchApp()
                    tap("#nav_player", scroll: .down)
                }.action {
                    tap("#txt_mini_title")
                }.expectation {
                    select("#txt_sheet_state").textIs("sheet=half", waitSeconds: 5)
                }
            }
            scene(2, "一覧の外の行を noScroll で押す") {
                action {
                    tap("#row_main_07", scroll: .noScroll)
                }.expectation {
                    select("#txt_player_result").textIs("player=main:row_main_07")
                }
            }
        }
    }
}
