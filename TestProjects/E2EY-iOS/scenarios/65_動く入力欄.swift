// 65_動く入力欄.swift
// 確かめる癖: id の無い入力欄が隙間なく並び、焦点が立つと一覧ごと上へ動く画面で、tap → ロケータ無しの type が叩いた欄へ入る。
// 叩いた時点の枠で焦点を見ると「焦点はよそ」と読み、その枠へ動いてきた隣の欄へ打って緑になる(echo で見分ける)。

import FTDSL

@TestClass
class 動く入力欄へ入力できること {

    @Test("欄を押して入力し、次の欄へ移って入力し、消す")
    func S0010() {
        scenario {
            scene(1, "先頭の欄を押して入力する") {
                condition {
                    launchApp()
                    tap("#nav_shifted_fields", scroll: .down)
                }.action {
                    tap("placeholder=項目 甲")
                    type("abc")
                }.expectation {
                    select("#txt_shifted_result").textIs("shifted=abc|-|-")
                }
            }
            scene(2, "次の欄を押して入力する") {
                action {
                    tap("placeholder=項目 乙")
                    type("def")
                }.expectation {
                    select("#txt_shifted_result").textIs("shifted=abc|def|-")
                }
            }
            scene(3, "欄を押して消す") {
                action {
                    tap("placeholder=項目 丙")
                    type("ghi")
                    tap("placeholder=項目 乙")
                    clearInput()
                }.expectation {
                    select("#txt_shifted_result").textIs("shifted=abc|-|ghi")
                }
            }
        }
    }

    @Test("同じ名前の欄が並ぶ形でも、押した欄へ入力する")
    func S0020() {
        scenario {
            scene(1, "先頭の欄へ入力する") {
                condition {
                    launchApp()
                    tap("#nav_shifted_fields", scroll: .down)
                    tap("#btn_shifted_same_names")
                }.action {
                    tap("placeholder=同じ名前&&[1]")
                    type("abc")
                }.expectation {
                    select("#txt_shifted_result").textIs("shifted=abc|-|-")
                }
            }
        }
    }
}
