// UIベンチマーク密度チップ.swift
// testbase 外(開発補助画面の回帰): UIベンチマーク画面(高密度カレンダー)の年数チップ
// 全4プリセット(1/3/6/12年)で benchmark_cell_count が正しい総日数を出すことを網羅検証する。
// 遷移・日ドリルダウン・日詳細から戻ったときの年数の保持は UIベンチマーク遷移.swift 側。ここは密度切替の全域網羅に限定。
//
// セル数は BASE_YEAR=2020 固定・現在時刻非依存の純関数(BenchmarkCalendarScreen.kt)。うるう年込みの
// 総日数: 1年=366 / 3年=1096 / 6年=2192 / 12年=4383(2020..2031 のうるう年は 2020/2024/2028)。
// 各 scene は「切替 action → 総日数 textIs」で差分検証(前 scene と必ず値が変わるので黙って未切替なら落ちる)。
//
// 注意(iOS の罠): 画面外(フォールド下)の day セルは accessibilityFrame が下端へ丸め込まれタップが
// 外れる。本シナリオは day タップを行わない(cell_count は画面上部の可視要素)ため iOS/Android 共に安全。
// 注意(iOS の罠2): Scaffold ルートの testTag(#screen_benchmark / #screen_benchmark_day)は iOS の
// AX ツリーに要素として現れず exist/ifCanSelect で解決できない(実行で確認)。着地判定は
// leaf 要素(#benchmark_cell_count / #slot_00 / #chip_years_n)で行う。

import FTDSL

@TestClass
class UIベンチマークの密度チップが正しいこと {

    // ログイン中はアカウント画面の項目が増えるので、前のシナリオのログイン状態に左右されないようにする
    func beforeEach() {
        // アプリのデータを消去する(ログアウトした状態から始めるため)
        clearAppData()
        // アプリを起動する
        launchApp()
    }

    @Test("年数チップで全4プリセットのセル数(総日数)に切り替えられる")
    func S0010() {
        scenario {
            scene(1, "アカウント → UIベンチマーク到達") {
                action {
                    // アカウントタブをタップする
                    tap("#tab_account")
                    // 「UIベンチマーク」をタップする
                    tap("#btn_benchmark")
                }.expectation {
                    // セル数が表示されていること
                    exist("#benchmark_cell_count")
                    // 年数チップ「3」が表示されていること
                    exist("#chip_years_3")
                }
            }
            scene(2, "1年 → 366セル") {
                action {
                    // 年数チップ「1」をタップする
                    tap("#chip_years_1")
                }.expectation {
                    // セル数が「セル数: 366」であること
                    select("#benchmark_cell_count").textIs("セル数: 366")
                }
            }
            scene(3, "3年 → 1096セル") {
                action {
                    // 年数チップ「3」をタップする
                    tap("#chip_years_3")
                }.expectation {
                    // セル数が「セル数: 1096」であること
                    select("#benchmark_cell_count").textIs("セル数: 1096")
                }
            }
            scene(4, "6年 → 2192セル") {
                action {
                    // 年数チップ「6」をタップする
                    tap("#chip_years_6")
                }.expectation {
                    // セル数が「セル数: 2192」であること
                    select("#benchmark_cell_count").textIs("セル数: 2192")
                }
            }
            scene(5, "12年 → 4383セル(最大密度)") {
                action {
                    // 年数チップ「12」をタップする
                    tap("#chip_years_12")
                }.expectation {
                    // セル数が「セル数: 4383」であること
                    select("#benchmark_cell_count").textIs("セル数: 4383")
                }
            }
            scene(6, "12年から3年へ戻すと1096セル") {
                action {
                    // 年数チップ「3」をタップする
                    tap("#chip_years_3")
                }.expectation {
                    // セル数が「セル数: 1096」であること
                    select("#benchmark_cell_count").textIs("セル数: 1096")
                }
            }
        }
    }
}
