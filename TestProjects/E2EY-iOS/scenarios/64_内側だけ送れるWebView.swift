// 64_内側だけ送れるWebView.swift
// 確かめる癖: 本文が送れず、ページの中の一覧(overflow: scroll の div)だけが送れる WebView で、送って折り返しの下の行へ届き、上へ戻れる。
// in-app ブリッジが払いの宛先を指の点の当たり判定の祖先から選ぶ形で、本文の側(余地なし)を「端」と読んで送らないと、行に届かず赤になる。

import FTDSL

@TestClass
class 内側だけ送れるWebViewの一覧を送れること {

    @Test("ページの中の一覧を下へ送って押し、上へ戻して押す")
    func S0010() {
        scenario {
            scene(1, "開く") {
                condition {
                    launchApp()
                    tap("#nav_webview_inner", scroll: .down)
                }.expectation {
                    select("wvin=*").textIs("wvin=none")
                }
            }
            scene(2, "折り返しの下の行へ送って押す") {
                action {
                    tap("内側 行 30", scroll: .down)
                }.expectation {
                    select("wvin=*").textIs("wvin=row_30")
                }
            }
            scene(3, "上へ戻して先頭の行を押す") {
                action {
                    tap("内側 行 01", scroll: .up)
                }.expectation {
                    select("wvin=*").textIs("wvin=row_01")
                }
            }
        }
    }
}
