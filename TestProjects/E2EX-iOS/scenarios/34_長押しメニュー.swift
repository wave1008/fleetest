// 34_長押しメニュー.swift
// 確かめる癖: 長押しで開くコンテキストメニュー(長押しの保持時間・メニューは別ウィンドウ)。
// S0020・S0030: キーボードを出したまま開いたメニューは台が縮み、台の縁・台の外の項目は切り取られて描かれない(開いてすぐ押す)。
// S0030 の scroll: は xcuitest モードに要る(台の外の項目は送らないと押せない)。

import FTDSL

@TestClass
class 長押しメニューを操作できること {

    @Test("行を長押しして複製")
    func S0010() {
        scenario {
            scene(1, "長押しして選ぶ") {
                condition {
                    launchApp()
                    tap("#nav_context", scroll: .down)
                }.action {
                    tap("#ctx_row_2", holdSeconds: 1.0)
                    tap("複製")
                }.expectation {
                    select("#txt_context_result").textIs("context=row2:copy")
                }
            }
        }
    }

    @Test("キーボードを出したままメニューを開き、台の縁の項目を押す")
    func S0020() {
        scenario {
            scene(1, "縁の項目") {
                condition {
                    launchApp()
                    tap("#nav_context", scroll: .down)
                }.action {
                    type("#field_ctx_note", "a")
                    tap("#btn_ctx_menu")
                    tap("項目 11")
                }.expectation {
                    select("#txt_context_result").textIs("context=menu:11")
                }
            }
        }
    }

    @Test("キーボードを出したままメニューを開き、台の外の項目を押す")
    func S0030() {
        scenario {
            scene(1, "台の外の項目") {
                condition {
                    launchApp()
                    tap("#nav_context", scroll: .down)
                }.action {
                    type("#field_ctx_note", "a")
                    tap("#btn_ctx_menu")
                    tap("項目 14", scroll: .down)
                }.expectation {
                    select("#txt_context_result").textIs("context=menu:14")
                }
            }
        }
    }
}
