// 63_半分覆われた行.swift
// 確かめる癖: 行の中心が浮いたボタンに覆われていても、見えている部分から行が押せる(覆いで断る規則の正しい例)。
// ボタン自体と、ボタンの下端の次の行(#row_q_04)も押せる。

import FTDSL

@TestClass
class 半分覆われた行を押せること {

    @Draft("既知の制約: 自前描画(Compose・Flutter)の木には塗り順が無く、行の中心を覆う浮いたボタンが手前だと言えないので、見えている部分を選んで押せない。iOS は撃つ前の文字の読み取りがボタンの文字を読み、ボタンの外に残る行の帯を押して緑(DR-333)。Android はアプリの VM サービスがボタンを手前と答えて撃たずに断る(DR-262)(UIKit・RN・Android の View は見えている部分を押して緑)")
    @Test("覆われた行・覆うボタン・次の行")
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
            scene(4, "ボタンの下の次の行を押す") {
                action {
                    tap("#row_q_04")
                }.expectation {
                    select("#txt_partial_result").textIs("partial=row_q_04")
                }
            }
        }
    }
}
