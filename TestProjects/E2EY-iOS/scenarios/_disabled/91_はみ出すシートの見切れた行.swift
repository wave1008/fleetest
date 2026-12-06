// 91_はみ出すシートの見切れた行.swift
// **陽性対照**(既定スイートには載せない): スクロールの無いシートの中で、画面の上端に見切れた行(木には居る)を探索で押すと、
// 見切れの寄せのドラッグを撃つ前にモーダルの関所が断る(シートの中に送れる容器が無い = 送るとシートの外 = 背面を払う)。
// 回すのは Scripts/e2e-negative.sh(期待値は Scripts/negative-controls.json)。
// 関所が寄せの前に無いと、寄せのドラッグをシートの上で2本撃ち、最後は in-app がシートの裏に隠れた行を直接押して ✅ になる
// (人は押せない = 誤った緑)
import FTDSL

@TestClass(platform: "ios")
class はみ出すシートの見切れた行 {

    @Test("シートの中で上端に見切れた行は、寄せを撃たずに断る")
    func S0010() {
        scenario {
            scene(1, "シートを開く") {
                condition {
                    launchApp()
                    tap("#nav_overflow_sheet", scroll: .down)
                    tap("#btn_open_overflow")
                }.expectation {
                    exist("#row_ov_05", waitSeconds: 5)
                }
            }
            scene(2, "上端に見切れた行を探索で押す") {
                action {
                    tap("#row_ov_00", scroll: .down)  // 赤が正常(関所が断る)
                }.expectation {
                    exist("#row_ov_05")
                }
            }
        }
    }
}
