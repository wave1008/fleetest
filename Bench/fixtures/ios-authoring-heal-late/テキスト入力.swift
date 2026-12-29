// テキスト入力画面で、単一行とパスワードを入力して送信できることを確かめる。

import FTDSL

@TestClass(platform: "ios")
class テキスト入力 {
    @Test("単一行とパスワードを入力して送信できる")
    func S0010() {
        scenario {
            scene(1, "入力画面を開く") {
                condition { launchApp() }
                .action { tap("#nav_input") }
                .expectation { select("#txt_echo_single").textIs("single=") }
            }
            scene(2, "単一行に入力する") {
                action {
                    tap("#field_single")
                    type("#field_single", "hello123")
                }.expectation { select("#txt_echo_single").textIs("single=hello123") }
            }
            scene(3, "パスワードに入力する") {
                action {
                    tap("#field_password")
                    type("#field_password", "secret42")
                }.expectation { select("#txt_echo_password").textIs("password=secret42") }
            }
            scene(4, "送信すると submitted に反映される") {
                action { tap("#btn_input_send") }
                .expectation { select("#txt_input_submitted").textIs("submitted=hello123") }
            }
        }
    }
}
