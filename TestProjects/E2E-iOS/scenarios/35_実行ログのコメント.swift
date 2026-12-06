// 35_実行ログのコメント.swift
// fleetest 機能: 実行ログのステップ表示にソースのコメントを使う(docs/user-docs/reference/testclass/testcode_structure_ja.md
// 「実行ログにはステップのコメントが出る」)。画面にはコメントだけ、記録(結果 JSON・events)には description と comment の両方。
// 期待する表示は各ステップのコメントそのもの。コメントの規則に当たる行には、どう出るべきかを scene の題に書く。

import FTDSL

@TestClass(platform: "ios")
class 実行ログにステップのコメントが出ること {

    @Test("直前の行・複数行・行末のコメント、同じ行のつなぎ、空行、グループ、分岐、ループ")
    func S0010() {
        scenario {
            scene(1, "直前の行のコメントと行末のコメント。行末のコメントの行の textIs は畳まれる") {
                condition {
                    // アプリを起動する
                    launchApp()
                }.expectation {
                    // ホーム画面が表示されていること
                    exist("#txt_home_marker")
                    select("#txt_screen_title").textIs("ホーム")  // 画面の題名がホームであること
                }
            }
            scene(2, "コメントの無いステップはコマンドのまま出る") {
                action {
                    // セレクタ画面を開く
                    tap("#nav_selector")
                }.expectation {
                    select("#txt_selector_result").textIs("result=-")
                }
            }
            scene(3, "複数行のコメントは1行につなぐ・空行で切れたコメントは付かない") {
                action {
                    // 「許可」ボタンを
                    // タップする
                    tap("#btn_allow")
                }.expectation {
                    // 結果が allow になること
                    select("#txt_selector_result").textIs("result=allow")
                    // このコメントは下の空行で切れるので、次のステップには付かない

                    select("#txt_selector_result").textIsNotEmpty()
                }
            }
            scene(4, "procedure は名前の1行にまとまる(中のコメントは使わない)・通らなかった分岐の中は出ない") {
                action {
                    procedure("結果を戻す") {
                        // このコメントは実行ログに出ない(procedure の名前で出る)
                        tap("#btn_selector_reset")
                        select("#txt_selector_result").textIs("result=-")
                    }
                    // 存在しないボタンがあれば押す(無いので中は実行されない)
                    ifCanSelect("#btn_none", waitSeconds: 1) {
                        // このコメントは実行ログに出ない
                        tap("#btn_none")
                    }
                }.expectation {
                    // 結果が空に戻ったこと
                    select("#txt_selector_result").textIs("result=-")
                }
            }
            scene(5, "ループで同じ行を繰り返すと毎回出る(畳まない)") {
                action {
                    for _ in 0..<2 {
                        // 「許可」ボタンをタップする(2回)
                        tap("#btn_allow")
                    }
                }.expectation {
                    // 結果が allow のままであること
                    select("#txt_selector_result").textIs("result=allow")
                }.action {
                    // ホームへ戻る
                    tap("#tab_home")
                }
            }
        }
    }

    @Test("describeCommand(実行時に決まる説明)と、@DescribeCommands を付けた別のファイルの共通関数・extension の中の関数のコメント")
    func S0020() {
        scenario {
            scene(1, "describeCommand は直後のステップの表示になり、// より優先する。ループでは回ごとの説明になる") {
                condition {
                    // アプリを起動する
                    launchApp()
                    // セレクタ画面を開く
                    tap("#nav_selector")
                }.action {
                    for name in ["許可", "許可"] {
                        describeCommand("「\(name)」ボタンをタップする(describeCommand)")
                        // このコメントは describeCommand に負けるので出ない
                        tap("#btn_allow")
                    }
                }.expectation {
                    describeCommand("結果が allow であること(describeCommand・つないだ textIs も1行に畳む)")
                    select("#txt_selector_result").textIs("result=allow")
                    describeCommand("直後にステップが無いので、この説明だけが1行で出る(✅ は付かない)")
                }
            }
            scene(2, "別のファイルの @DescribeCommands の関数と extension の中の関数のコメントが出る。procedure の前の describeCommand は1行で出る") {
                action {
                    // 共通関数で結果を戻す
                    E2E実行ログの共通.結果を戻す()
                    describeCommand("procedure の前の describeCommand は1行で出る")
                    procedure("もう一度戻す") {
                        // procedure の中のコメントは出ない
                        tap("#btn_selector_reset")
                    }
                }.expectation {
                    結果が空であることを確かめる()
                }
            }
            scene(3, "ブロックの中(if・for・ifCanSelect)のステップは1段ずつ字下げして出る。procedure は呼んだ行の深さで出る。withScrollDown の中は下げない。別々に出す文の間は空行で区切る") {
                action {
                    // 「許可」ボタンがあれば
                    ifCanSelect("#btn_allow") {
                        // 「許可」ボタンをタップする(1段)
                        tap("#btn_allow")

                        for _ in 0..<1 {
                            // 結果を戻す(2段)
                            tap("#btn_selector_reset")
                        }
                    }

                    if true {
                        procedure("もう一度戻す(1段)") {
                            tap("#btn_selector_reset")
                            describeCommand("procedure の中の最後の説明は外の次のステップに付かない")
                        }
                    }

                    withScrollDown {
                        // 結果を戻す(withScrollDown の中は字下げしない)
                        tap("#btn_selector_reset")
                    }

                    procedure("手順で結果を戻す") {
                        tap("#btn_selector_reset")
                    }
                }.expectation {
                    // 結果が空であること(字下げなし)
                    select("#txt_selector_result").textIs("result=-")
                }.action {
                    // ホームへ戻る
                    tap("#tab_home")
                }
            }
        }
    }

    @Test("コメントは空行までの続くステップを覆い、最後のステップで1回だけ出る。procedure は最後に名前の1行")
    func S0030() {
        scenario {
            scene(1, "// が2つの確認を覆い、2つ目のところで1行だけ出る。空行の後のステップはコマンドのまま出る") {
                condition {
                    // アプリを起動する
                    launchApp()
                    // セレクタ画面を開く
                    tap("#nav_selector")
                }.expectation {
                    // 結果の欄と「許可」ボタンが表示されていること(2つの確認が1行で出る)
                    exist("#txt_selector_result")
                    exist("#btn_allow")

                    exist("#btn_selector_reset")
                }
            }
            scene(2, "procedure は中を畳み、最後に名前の1行") {
                action {
                    procedure("「許可」を押してから結果を戻す") {
                        tap("#btn_allow")
                        tap("#btn_selector_reset")
                    }
                    procedure("もう一度「許可」を押してから戻す") {
                        tap("#btn_allow")
                        tap("#btn_selector_reset")
                    }
                }.expectation {
                    // 結果が空であること
                    select("#txt_selector_result").textIs("result=-")
                }.action {
                    // ホームへ戻る
                    tap("#tab_home")
                }
            }
        }
    }
}
