// コントロール画面でスイッチとチェックボックスを ON にできることを確かめる。

import FTDSL

@TestClass(platform: "ios")
class コントロール {
    @Test("スイッチとチェックボックスを ON にできる")
    func S0010() {
        scenario {
            scene(1, "コントロール画面を開く") {
                condition { launchApp() }
                .action { tap("#tab_controls") }
                .expectation { }
            }
            scene(2, "スイッチとチェックボックスを ON にする") {
                action {
                    tap("#sw_notify")
                    tap("#cb_agree")
                }.expectation { }
            }
        }
    }
}
