// 36_入力の種類.swift
// 確かめる癖: 数字キーパッド・パスワード・複数行・IME の「次へ」・オートコンプリート・キーボードに隠れる欄。

import FTDSL

@TestClass
class 入力の種類ごとに入力できること {

    @Test("数字・パスワード・複数行")
    func S0010() {
        scenario {
            scene(1, "数字") {
                condition {
                    launchApp()
                    tap("#nav_inputs", scroll: .down)
                }.action {
                    type("#field_number", "123")
                }.expectation {
                    select("#txt_number_echo").textIs("number=123")
                }
            }
            scene(2, "パスワード") {
                action {
                    type("#field_password", "secret")
                }.expectation {
                    select("#txt_password_echo").textIs("password_len=6")
                }
            }
            scene(3, "複数行") {
                action {
                    type("#field_multiline", "a\nb\nc")
                }.expectation {
                    select("#txt_multiline_echo").textIs("lines=3")
                }
            }
            scene(4, "複数行の欄では pressEnter が改行になる") {
                action {
                    // Android は IME アクションでなくキーイベントの改行(複数行の Compose / RN で ACTION_IME_ENTER が空振りしていた)
                    type("#field_multiline", "d", replace: true)
                    pressEnter()
                    type("e", replace: false)
                }.expectation {
                    select("#txt_multiline_echo").textIs("lines=2")
                }
            }
        }
    }

    @Test("IME の「次へ」で次の欄へ焦点が移る")
    func S0020() {
        scenario {
            scene(1, "姓を入れて次へ") {
                condition {
                    launchApp()
                    tap("#nav_inputs", scroll: .down)
                }.action {
                    type("#field_first", "山田")
                    pressEnter()
                }.expectation {
                    select("#txt_focus_echo").textIs("focus=second")
                }
            }
        }
    }

    @Draft("既知の制約: iOS の in-app ブリッジはキーボードの下の要素を押せない(候補がキーボードに隠れる。XCUITest と Android は緑)")
    @Test("オートコンプリートの候補を選ぶ")
    func S0030() {
        scenario {
            scene(1, "Ja と打って Japan") {
                condition {
                    launchApp()
                    tap("#nav_inputs", scroll: .down)
                }.action {
                    type("#field_auto", "Ja")
                    // 候補は欄の下に出てキーボードに隠れる(in-app はキーボードの上を押せない)。先に閉じる
                    // (iOS の hideKeyboard は使えないので pressEnter で閉じる)
                    pressEnter()
                    // 候補は打った後に遅れて出る(非同期)。出るまで待ってから押す
                    tap("#auto_opt_japan", waitSeconds: 5)
                }.expectation {
                    select("#txt_auto_echo").textIs("auto=Japan")
                }
            }
        }
    }

    @Test("キーボードに隠れる位置の欄へ入力")
    func S0040() {
        scenario {
            scene(1, "下の欄") {
                condition {
                    launchApp()
                    tap("#nav_inputs", scroll: .down)
                }.action {
                    type("#field_bottom", "xyz", scroll: .down)
                }.expectation {
                    select("#txt_bottom_echo", scroll: .down).textIs("bottom=xyz")
                }
            }
        }
    }

    @Test("横向きで一覧が丸ごとキーボードの下に入っても、下の欄へ入力できる")
    @ExcludesDevice(.iosMode(.xcuitest))  // xcuitest モードの RN はキーボードを副作用なしに閉じられない(探索は失敗文でそう言う)
    func S0050() {
        scenario {
            scene(1, "横向きの下の欄") {
                condition {
                    launchApp()
                    tap("#nav_inputs", scroll: .down)
                }.action {
                    // 上の欄に焦点を置いてから横にすると、一覧が丸ごとキーボードの下に入る(払いが一覧へ届かない)。
                    // 探索はキーボードを閉じて探し直す(iOS の inapp-boost は RN の欄の焦点を外して閉じる)
                    type("#field_first", "ab")
                    rotateTo(.landscape)
                    type("#field_bottom", "xyz", scroll: .down)
                    // Android の横向きのキーボードは表示を覆う
                    android { hideKeyboard() }
                }.expectation {
                    select("#txt_bottom_echo").textIs("bottom=xyz")
                }
            }
        }
    }

    @Test("横向きで入力欄の一覧が画面の下半分にあっても、下の欄へ入力できる")
    func S0060() {
        scenario {
            scene(1, "横向きの下の欄(キーボードなし)") {
                condition {
                    launchApp()
                    tap("#nav_inputs", scroll: .down)
                    rotateTo(.landscape)
                }.action {
                    // iOS の横向きでは既定の払い(画面の真ん中)が一覧の外に落ち、探索は画面に1つだけの一覧の中で払い直す
                    // (複数行の欄も scroll の印を持つが、一覧には数えない)。Android は既定の払いで届く
                    type("#field_bottom", "xyz", scroll: .down)
                }.expectation {
                    select("#txt_bottom_echo").textIs("bottom=xyz")
                }
            }
        }
    }
}
