// SemanticsOrderReason.swift
// ブリッジの `POST /semanticsorder` が「答えられない」と返す理由の語彙(Android の Flutter の手前取り)。ブリッジの共有ソースには足さない

import Foundation

public enum SemanticsOrderReason {
    /// ブリッジの理由の語彙(FlutterSemanticsOrder.java の REASON_NO_VM_SERVICE と同じ綴り。`SemanticsOrderWireSyncTests`)
    public static let noVMService = "no-vm-service"
    /// 聞き直しても変わらない理由(木の形・アプリのビルド)。これ以外(no-snapshot / no-pid / dump-failed / timeout / empty-dump)は一時的。
    /// 綴りは FlutterSemanticsOrder.java の REASON_*(`SemanticsOrderWireSyncTests`)
    static let lasting: Set<String> = ["no-virtual-nodes", "multiple-hosts", noVMService]
}
