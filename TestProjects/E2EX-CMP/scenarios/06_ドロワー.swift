// 06_ドロワー.swift
// 確かめる癖: ModalNavigationDrawer(閉じていても木に残るか・スクリム・横の払いで開く)。

import FTDSL

@TestClass
class ドロワーを操作できること {

    @Test("ボタンで開いて項目を選ぶ")
    func S0010() {
        scenario {
            scene(1, "閉じている間は項目が見えない") {
                condition {
                    launchApp()
                    tap("#nav_drawer")
                }.expectation {
                    select("#txt_drawer_state").textIs("drawerOpen=false")
                    notExist("#drawer_item_sent")
                }
            }
            // 開いている間、iOS は背後の画面を木から外す(スクリムの「閉じる」ボタンだけが残る)ので、
            // 背後の #txt_drawer_state は閉じてから読む
            scene(2, "開く") {
                action {
                    tap("#btn_open_drawer")
                }.expectation {
                    exist("#txt_drawer_header")
                }
            }
            scene(3, "送信済みを選ぶと閉じる") {
                action {
                    tap("#drawer_item_sent")
                }.expectation {
                    select("#txt_drawer_result").textIs("drawer=sent")
                    select("#txt_drawer_state").textIs("drawerOpen=false")
                }
            }
        }
    }

    @Test("左から右へ払って開き、右から左へ払って閉じる")
    func S0020() {
        scenario {
            scene(1, "払って開く") {
                condition {
                    launchApp()
                    tap("#nav_drawer")
                }.action {
                    flickLeftToRight()
                }.expectation {
                    exist("#txt_drawer_header")
                }
            }
            scene(2, "払って閉じる") {
                action {
                    flickRightToLeft()
                }.expectation {
                    select("#txt_drawer_state").textIs("drawerOpen=false")
                }
            }
        }
    }

    // OI-552 の再現手順(Scripts/soak-targets.json が名指す)。合否は緑のまま。見るのは scene 2 の exist の
    // 所要・注記 stale-screenshot と trace の stale-frame(前の notExist が XCUITest に退いた回だけ遅くなる)
    @Test("開いたまま無い要素を送って探しても、開いた面の項目をすぐ検証できる")
    func S0030() {
        scenario {
            scene(1, "開く") {
                condition {
                    launchApp()
                    tap("#nav_drawer")
                }.action {
                    tap("#btn_open_drawer")
                }.expectation {
                    exist("#drawer_item_inbox")
                }
            }
            scene(2, "無い要素を下へ送って探した後も開いたまま") {
                action {
                    notExist("#oi552_absent", scroll: .down)
                }.expectation {
                    exist("#drawer_item_inbox")
                }
            }
        }
    }
}
