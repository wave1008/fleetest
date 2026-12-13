// 60_スクロールで隠れるバー.swift
// 確かめる癖: 下へ送るとバー・FAB が隠れ(in-app は木から外れ、XCUITest は画面外へ動いて木に残る)、少しでも戻すと現れる。
// 直前に送った向き次第で、撃つ対象が消えている・画面外に居る。

import FTDSL

@TestClass
class スクロールで隠れるバーを扱えること {

    // SwiftUI は FAB・バーを offset + 不透明度 0 で隠す。in-app は隠れた部品を木から外し、XCUITest は木に残す
    // (.accessibilityHidden を付けても残った)ので、隠れたことの確かめ方がモードで割れる
    @Test("下へ送ると隠れ、戻すと現れて押せる(in-app は木から外れる)")
    @RequiresDevice(.iosMode(.inappBoost))
    func S0010() {
        scenario {
            scene(1, "開く(バーが出ている)") {
                condition {
                    launchApp()
                    tap("#nav_hide_bars")
                }.action {
                    tap("#btn_top_action")
                }.expectation {
                    select("#txt_bars_state").textIs("bars=shown")
                    select("#txt_hide_result").textIs("hide=top_action")
                }
            }
            scene(2, "下へ送るとバーが隠れる") {
                action {
                    scrollDown()
                }.expectation {
                    select("#txt_bars_state", waitSeconds: 3).textIs("bars=hidden")
                    notExist("#fab_hiding")
                }
            }
            scene(3, "少し戻すと現れる") {
                action {
                    scrollUp()
                }.expectation {
                    select("#txt_bars_state", waitSeconds: 3).textIs("bars=shown")
                    exist("#fab_hiding")
                }
            }
            scene(4, "FAB と下部バーを押す") {
                action {
                    tap("#fab_hiding")
                }.expectation {
                    select("#txt_hide_result").textIs("hide=fab")
                }.action {
                    tap("#btn_bottom_b")
                }.expectation {
                    select("#txt_hide_result").textIs("hide=bottom_b")
                }
            }
        }
    }

    @Test("深い行へ送ったあと、行を押す")
    func S0020() {
        scenario {
            scene(1, "行 33 まで送って押す") {
                condition {
                    launchApp()
                    tap("#nav_hide_bars")
                }.action {
                    tap("#row_h_33", scroll: .down)
                }.expectation {
                    select("#txt_hide_result").textIs("hide=row_h_33")
                }
            }
        }
    }

    @Test("下へ送ると隠れ、戻すと現れる(XCUITest は画面外で木に残る)")
    @RequiresDevice(.iosMode(.xcuitest))
    func S0030() {
        scenario {
            scene(1, "開く(バーが出ている)") {
                condition {
                    launchApp()
                    tap("#nav_hide_bars")
                }.action {
                    tap("#btn_top_action")
                }.expectation {
                    select("#txt_bars_state").textIs("bars=shown")
                    select("#txt_hide_result").textIs("hide=top_action")
                }
            }
            scene(2, "下へ送るとバーが隠れる") {
                action {
                    scrollDown()
                }.expectation {
                    select("#txt_bars_state", waitSeconds: 3).textIs("bars=hidden")
                    // FAB の中心は容器の下端から 96pt 上(下部バー 52 + 余白 16 + 半分 28)に居て 142pt ずらす = 下端から 46pt 下で、
                    // 下の安全領域(最大 34pt)より外 = 木に残っていても判定で確かめられる
                    //
                    // 隠れた FAB は描かれていない(中心が画面外)
                    exist("#fab_hiding", visibility: .hidden, waitSeconds: 5)
                }
            }
            scene(3, "少し戻すと現れる") {
                action {
                    scrollUp()
                }.expectation {
                    select("#txt_bars_state", waitSeconds: 3).textIs("bars=shown")
                    exist("#fab_hiding")
                }
            }
        }
    }

    @Draft("既知の制約(OI-211): 送って戻した FAB に XCUITest の isHittable が false を返し(本物のタッチは FAB に届く)、xcuitest モードには届き先を確かめる材料が無いので tap(\"#fab_hiding\") を撃たずに断る。in-app の S0010 は押せる")
    @Test("戻した直後に FAB と下部バーを押せる(XCUITest)")
    @RequiresDevice(.iosMode(.xcuitest))
    func S0040() {
        scenario {
            scene(1, "開いて下へ送るとバーが隠れる") {
                condition {
                    launchApp()
                    tap("#nav_hide_bars")
                    tap("#btn_top_action")
                }.action {
                    scrollDown()
                }.expectation {
                    select("#txt_bars_state", waitSeconds: 3).textIs("bars=hidden")
                }
            }
            scene(2, "少し戻すと現れる") {
                action {
                    scrollUp()
                }.expectation {
                    select("#txt_bars_state", waitSeconds: 3).textIs("bars=shown")
                    exist("#fab_hiding")
                }
            }
            scene(3, "FAB と下部バーを押す") {
                action {
                    tap("#fab_hiding")
                }.expectation {
                    select("#txt_hide_result").textIs("hide=fab")
                }.action {
                    tap("#btn_bottom_b")
                }.expectation {
                    select("#txt_hide_result").textIs("hide=bottom_b")
                }
            }
        }
    }
}
