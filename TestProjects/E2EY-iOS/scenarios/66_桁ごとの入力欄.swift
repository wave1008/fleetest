// 66_桁ごとの入力欄.swift
// 確かめる癖: 1文字入るたびにアプリが焦点を次の欄へ進める画面で、ロケータ無しの type が進んだ先へ入る。
// 叩いた欄に焦点が無いことを「叩いたのに来ていない」と読むと、打ち終えた欄へ戻って緑になる(echo で見分ける)。

import FTDSL

@TestClass
class 桁ごとの欄へ続けて入力できること {

    @Test("先頭の欄を押して1文字ずつ入力する")
    func S0010() {
        scenario {
            scene(1, "4桁を続けて入力する") {
                condition {
                    launchApp()
                    tap("#nav_digit_fields", scroll: .down)
                }.action {
                    tap("#field_digit_1")
                    type("1")
                    type("2")
                    type("3")
                    type("4")
                }.expectation {
                    select("#txt_digit_result").textIs("digits=1|2|3|4")
                }
            }
            scene(2, "先頭の欄から入力し直す") {
                action {
                    tap("#field_digit_1")
                    type("5")
                    type("6")
                }.expectation {
                    select("#txt_digit_result").textIs("digits=5|6|3|4")
                }
            }
        }
    }

    @Test("欄を指定して入力した後、続きを1文字ずつ入力する")
    func S0020() {
        scenario {
            scene(1, "欄を指定した入力に続けて入力する") {
                condition {
                    launchApp()
                    tap("#nav_digit_fields", scroll: .down)
                }.action {
                    type("#field_digit_1", "1")
                    type("2")
                    type("3", replace: false)
                }.expectation {
                    select("#txt_digit_result").textIs("digits=1|2|3|-")
                }
            }
        }
    }

    @Test("最後の欄では、キーボードを閉じた後の追記が同じ欄へ入る")
    func S0030() {
        scenario {
            scene(1, "最後の欄へ続けて入力する") {
                condition {
                    launchApp()
                    tap("#nav_digit_fields", scroll: .down)
                }.action {
                    tap("#field_digit_4")
                    type("1")
                    hideKeyboard()
                    type("2", replace: false)
                }.expectation {
                    select("#txt_digit_result").textIs("digits=-|-|-|12")
                }
            }
        }
    }
}
