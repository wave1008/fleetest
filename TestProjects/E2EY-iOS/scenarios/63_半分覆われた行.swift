// 63_半分覆われた行.swift
// 確かめる癖: 行の中心が浮いたボタンに覆われていても、見えている上の部分を押せば行が押せる(当たり判定で断らない反例)。

import FTDSL

@TestClass
class 半分覆われた行を押せること {

    @Test("覆われた行・覆うボタン・その下の行を押す")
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
            scene(2, "半分覆われた行を押す") {
                action {
                    tap("#row_q_03")
                }.expectation {
                    select("#txt_partial_result").textIs("partial=row_q_03")
                }
            }
            scene(3, "覆うボタンを押す") {
                action {
                    tap("#btn_partial_cover")
                }.expectation {
                    select("#txt_partial_result").textIs("partial=cover")
                }
            }
            scene(4, "覆うボタンの下の行を押す") {
                action {
                    tap("#row_q_04")
                }.expectation {
                    select("#txt_partial_result").textIs("partial=row_q_04")
                }
            }
        }
    }
}
