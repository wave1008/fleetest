// 63_半分覆われた行.swift
// 確かめる癖: 行の中心が浮いたボタンに覆われている。見えている上の部分を押せば行が押せる(中心を押すとボタンに当たる)
// = 「押すと覆いに当たる」と断る規則の正しい例(反例)。

import FTDSL

@TestClass
class 半分覆われた行を押せること {

    @Test("覆われた行の見えている部分を押す")
    func S0010() {
        scenario {
            scene(1, "開く") {
                condition {
                    launchApp()
                    tap("#nav_partial", scroll: .down)
                }.expectation {
                    select("#txt_partial_result").textIs("partial=none")
                }
            }
            scene(2, "半分覆われた行") {
                action {
                    tap("#row_q_03")
                }.expectation {
                    select("#txt_partial_result").textIs("partial=row_q_03")
                }
            }
            scene(3, "覆うボタン") {
                action {
                    tap("#btn_partial_cover")
                }.expectation {
                    select("#txt_partial_result").textIs("partial=cover")
                }
            }
            scene(4, "ボタンの下の行") {
                action {
                    tap("#row_q_04")
                }.expectation {
                    select("#txt_partial_result").textIs("partial=row_q_04")
                }
            }
        }
    }
}
