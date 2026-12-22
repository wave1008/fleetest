// 43_秘密欄の打ち直し.swift
// 確かめる癖: 焦点を取り戻した secure 欄への追記(replace: false)は、本物の打鍵と同じく「消してから打つ」になる(in-app で連結にならない)。
// type の既定は置き換えなので、この癖を踏むには replace: false を明示する。

import FTDSL

@TestClass
class 秘密欄は打ち直すと置き換わること {

    @Test("パスワードを打ち直す")
    func S0010() {
        scenario {
            scene(1, "別の欄を挟んで打ち直す") {
                condition {
                    launchApp()
                    tap("#nav_inputs", scroll: .down)
                }.action {
                    type("#field_password", "abc")
                    type("#field_number", "1")
                    type("#field_password", "de", replace: false)
                }.expectation {
                    select("#txt_password_echo").textIs("password_len=2")
                }
            }
        }
    }
}
