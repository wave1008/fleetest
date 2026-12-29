// ホームからセレクタ画面へ遷移して戻れることを確かめる。

import FTDSL

@TestClass(platform: "ios")
class 画面遷移 {
    @Test("セレクタ画面へ遷移して戻れる")
    func S0010() {
        scenario {
            scene(1, "起動するとホームが出る") {
                condition { launchApp() }
                .expectation { select("#txt_screen_title").textIs("ホーム") }
            }
            scene(2, "セレクタ画面へ遷移して戻る") {
                action { tap("#nav_selectors") }
                .expectation { select("#txt_screen_title").textIs("Selector") }
                .action { tap("#btn_back") }
                .expectation { select("#txt_screen_title").textIs("ホーム") }
            }
        }
    }
}
