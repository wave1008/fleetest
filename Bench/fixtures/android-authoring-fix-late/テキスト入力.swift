// テキスト入力画面で、単一行とパスワードを入力して送信できることを確かめる。
// 送信の前にキーボードを閉じる(背の低い画面では送信ボタンがキーボードに隠れる)。

import FTDSL

@TestClass(platform: "android")
class テキスト入力 {
    @Test("単一行とパスワードを入力して送信できる")
    func S0010() {
        scenario {
            scene(1, "入力画面を開く") {
                condition {
                    launchApp()
                }.action {
                    tap("#nav_input")
                }.expectation {
                    select("#txt_echo_single").textIs("single=")
                }
            }
            scene(2, "単一行に入力する") {
                action {
                    tap("#field_single")
                    type("#field_single", "hello123")
                }.expectation {
                    select("#txt_echo_single").textIs("single=hello123")
                }
            }
            scene(3, "パスワードに入力する") {
                action {
                    tap("#field_password")
                    type("#field_password", "secret42")
                }.expectation {
                    select("#txt_echo_password").textIs("password=secret42")
                }
            }
            scene(4, "送信すると submitted に反映される") {
                action {
                    hideKeyboard()
                    tap("#btn_input_send")
                }.expectation {
                    select("#txt_input_submitted").textIs("submitted=hello123")
                }
            }
        }
    }
}
