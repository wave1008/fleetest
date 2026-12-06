// 35_実行ログのコメントの共通関数.swift
// fleetest 機能: @DescribeCommands(DR-273)。@TestClass の外(別のファイル)の関数(extension の中の関数も)のステップも、直前の // コメントで実行ログに出る。
// 35_実行ログのコメント.swift の S0020 が呼ぶ。

import FTDSL

enum E2E実行ログの共通 {
    @DescribeCommands
    static func 結果を戻す() {
        // 「リセット」ボタンをタップする(@DescribeCommands の関数)
        tap("#btn_selector_reset")
    }
}

extension 実行ログにステップのコメントが出ること {
    @DescribeCommands
    func 結果が空であることを確かめる() {
        // 結果が空に戻っていること(extension の中の @DescribeCommands の関数)
        select("#txt_selector_result").textIs("result=-")
    }
}
