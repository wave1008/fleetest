// 90_半分のシートの裏の行.swift
// **陽性対照**(既定スイートには載せない): SwiftUI の半分のシートに中心を覆われた背面の行への tap が、XCTest が覆いの外に
// 選んだ点(iOS 26 以降の浮いたシートの左右の隙間 = 人も押せる)を押して効くことを DSL で確かめる。
// 回すのは Scripts/e2e-negative.sh(期待値は Scripts/negative-controls.json)。
// inapp-boost モードの座標タップは in-app が点を含む最小の要素を activate する。行は外側の `clickable` とボタンが同じ枠で、
// 外側を選ぶと tap は ✅ のまま効かず scene 4 の textIs が赤になる。
// scene 2・3 は対照(見えている背面の行・シートの行は撃つ)
import FTDSL

@TestClass(platform: "ios")
class 半分のシートの裏の行 {

    @Test("半分のシートの裏の行を覆いの外の点で押す")
    func S0010() {
        scenario {
            scene(1, "半分へ") {
                condition {
                    launchApp()
                    tap("#nav_player")
                    select("#txt_sheet_state", waitSeconds: 5).textIs("sheet=collapsed")
                }.action {
                    tap("#txt_mini_title")
                }.expectation {
                    select("#txt_sheet_state", waitSeconds: 5).textIs("sheet=half")
                }
            }
            scene(2, "見えている背面の行(対照)") {
                action {
                    tap("#row_main_01")
                }.expectation {
                    select("#txt_player_result").textIs("player=main:row_main_01")
                }
            }
            scene(3, "シートの行(対照)") {
                action {
                    tap("#queue_row_01")
                }.expectation {
                    select("#txt_player_result").textIs("player=queue:queue_row_01")
                }
            }
            scene(4, "シートの裏の背面の行") {
                action {
                    tap("#row_main_08")
                }.expectation {
                    select("#txt_player_result").textIs("player=main:row_main_08")
                }
            }
        }
    }
}
