// 01_ナビゲーション.swift
// 確かめる癖: ホームの 12 行(小さい画面では下の行が折り返しの下)へ scroll: .down で届く・アイコンだけの戻る(#btn_back)で
// ホームへ戻る・システムの戻る(Android の back / iOS のエッジスワイプ)。契約は E2EYAppCMP/docs/ui-contract.md。

import FTDSL

@TestClass
class ホームから各画面へ行って戻れること {

    @Test("12 画面すべてへ #id で入り、アイコンだけの戻るでホームへ戻る")
    func S0010() {
        scenario {
            scene(1, "ホームが出る") {
                condition {
                    launchApp()
                }.expectation {
                    select("#txt_screen_title").textIs("E2EY ホーム")
                }
            }
            scene(2, "入れ子スクロールへ入って戻る") {
                action {
                    tap("#nav_nested", scroll: .down)
                }.expectation {
                    select("#txt_screen_title").textIs("入れ子スクロール")
                }.action {
                    tap("#btn_back")
                }.expectation {
                    select("#txt_screen_title").textIs("E2EY ホーム")
                }
            }
            scene(3, "反転チャットへ入って戻る") {
                action {
                    tap("#nav_chat", scroll: .down)
                }.expectation {
                    select("#txt_screen_title").textIs("反転チャット")
                }.action {
                    tap("#btn_back")
                }.expectation {
                    select("#txt_screen_title").textIs("E2EY ホーム")
                }
            }
            scene(4, "読み込みの状態へ入って戻る") {
                action {
                    tap("#nav_loading", scroll: .down)
                }.expectation {
                    select("#txt_screen_title").textIs("読み込みの状態")
                }.action {
                    tap("#btn_back")
                }.expectation {
                    select("#txt_screen_title").textIs("E2EY ホーム")
                }
            }
            scene(5, "スワイプの操作へ入って戻る") {
                action {
                    tap("#nav_swipe_actions", scroll: .down)
                }.expectation {
                    select("#txt_screen_title").textIs("スワイプの操作")
                }.action {
                    tap("#btn_back")
                }.expectation {
                    select("#txt_screen_title").textIs("E2EY ホーム")
                }
            }
            scene(6, "選択モードへ入って戻る") {
                action {
                    tap("#nav_select", scroll: .down)
                }.expectation {
                    select("#txt_screen_title").textIs("選択モード")
                }.action {
                    tap("#btn_back")
                }.expectation {
                    select("#txt_screen_title").textIs("E2EY ホーム")
                }
            }
            scene(7, "文中リンクへ入って戻る") {
                action {
                    tap("#nav_links", scroll: .down)
                }.expectation {
                    select("#txt_screen_title").textIs("文中リンク")
                }.action {
                    tap("#btn_back")
                }.expectation {
                    select("#txt_screen_title").textIs("E2EY ホーム")
                }
            }
            scene(8, "PIN と OTPへ入って戻る") {
                action {
                    tap("#nav_pin", scroll: .down)
                }.expectation {
                    select("#txt_screen_title").textIs("PIN と OTP")
                }.action {
                    tap("#btn_back")
                }.expectation {
                    select("#txt_screen_title").textIs("E2EY ホーム")
                }
            }
            scene(9, "戻るの横取りへ入って戻る") {
                action {
                    tap("#nav_back_guard", scroll: .down)
                }.expectation {
                    select("#txt_screen_title").textIs("戻るの横取り")
                }.action {
                    tap("#btn_back")
                }.expectation {
                    select("#txt_screen_title").textIs("E2EY ホーム")
                }
            }
            scene(10, "引き伸ばせるシートへ入って戻る") {
                action {
                    tap("#nav_player", scroll: .down)
                }.expectation {
                    select("#txt_screen_title").textIs("引き伸ばせるシート")
                }.action {
                    tap("#btn_back")
                }.expectation {
                    select("#txt_screen_title").textIs("E2EY ホーム")
                }
            }
            scene(11, "スクロールで隠れるバーへ入って戻る") {
                action {
                    tap("#nav_hide_bars", scroll: .down)
                }.expectation {
                    select("#txt_screen_title").textIs("スクロールで隠れるバー")
                }.action {
                    tap("#btn_back")
                }.expectation {
                    select("#txt_screen_title").textIs("E2EY ホーム")
                }
            }
            scene(12, "折りたたみヘッダとタブへ入って戻る") {
                action {
                    tap("#nav_tab_header", scroll: .down)
                }.expectation {
                    select("#txt_screen_title").textIs("折りたたみヘッダとタブ")
                }.action {
                    tap("#btn_back")
                }.expectation {
                    select("#txt_screen_title").textIs("E2EY ホーム")
                }
            }
            scene(13, "高さの揃わないグリッドへ入って戻る") {
                action {
                    tap("#nav_staggered", scroll: .down)
                }.expectation {
                    select("#txt_screen_title").textIs("高さの揃わないグリッド")
                }.action {
                    tap("#btn_back")
                }.expectation {
                    select("#txt_screen_title").textIs("E2EY ホーム")
                }
            }
            scene(14, "半分覆われた行へ入って戻る") {
                action {
                    tap("#nav_partial", scroll: .down)
                }.expectation {
                    select("#txt_screen_title").textIs("半分覆われた行")
                }.action {
                    tap("#btn_back")
                }.expectation {
                    select("#txt_screen_title").textIs("E2EY ホーム")
                }
            }
        }
    }

    @Test("システムの戻る(back)でホームへ戻る")
    func S0020() {
        scenario {
            scene(1, "反転チャットへ") {
                condition {
                    launchApp()
                }.action {
                    tap("#nav_chat")
                }.expectation {
                    select("#txt_screen_title").textIs("反転チャット")
                }
            }
            scene(2, "back でホームへ") {
                action {
                    back()
                }.expectation {
                    select("#txt_screen_title").textIs("E2EY ホーム")
                }
            }
        }
    }

    // 戻る身振りの無い最初の画面の back() は撃たない(左端のドラッグが真ん中の行を押して別の画面へ進んでいた。注記 back-no-gesture。DR-294)
    @Test("最初の画面の back は行を押さず、ホームに留まる")
    // Android の最初の画面の back はアプリを抜ける(back-left-app)。xcuitest モードには「戻る身振りが無い」の答えが無く左端をドラッグする(DR-294)
    @RequiresDevice(.os("iOS *"), .iosMode("inapp-boost"))
    func S0030() {
        scenario {
            scene(1, "ホームで back") {
                condition {
                    launchApp()
                }.action {
                    back()
                }.expectation {
                    select("#txt_screen_title").textIs("E2EY ホーム")
                }
            }
        }
    }
}
