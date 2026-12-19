// 64_下端の棚.swift
// 確かめる癖: 横に送れる棚が縦の一覧の下端に上の 1/3 だけ見える(空きの高さを一覧の高さから決める = 画面の高さによらない)。
// 横の探索は先に外側の縦の一覧を送って棚を窓の中へ入れてから横へ払う(見えている帯の中心線で払うと画面の下端に乗る)。

import FTDSL

@TestClass
class 下端の棚のカードを横の探索で押せること {

    @Test("下端に少しだけ見える棚の奥のカードを押す")
    func S0010() {
        scenario {
            scene(1, "開く") {
                condition {
                    launchApp()
                    tap("#nav_edge_shelf", scroll: .down)
                }.expectation {
                    select("#txt_edge_shelf_result").textIs("edge=none")
                }
            }
            scene(2, "棚の奥のカードを横の探索で押す") {
                action {
                    withScrollRight(scrollFrame: "#edge_shelf") {
                        tap("#edge_card_12")
                    }
                }.expectation {
                    select("#txt_edge_shelf_result").textIs("edge=edge_card_12")
                }
            }
        }
    }
}
