// テストクラス/シナリオのメタデータと、objc ランタイムによるシナリオ自動発見。
// @TestClass マクロがこれらへの conformance・登録クラスを生成する(手書きも可能)。

import Foundation
import ObjectiveC

// FTDSL を import すれば FTCore の型(FTSwipeDirection 等)もそのまま使えるようにする
@_exported import FTCore

/// 1 シナリオ(@Test メソッド)のメタデータ
public struct FTScenarioDescriptor: Sendable {
    /// メソッド名(日本語可)
    public let name: String
    /// @Test の引数タイトル
    public let title: String
    /// @Deleted(クラスまたはメソッド)による論理削除。一括実行から除外される
    public let deleted: Bool
    /// @Draft(クラスまたはメソッド)による実装中マーク。一括実行から除外される
    /// (@Deleted との違いは意味だけ。両方付いているときは deleted を優先表示する)
    public let draft: Bool
    /// @Test(platform:)。"ios" / "android" / nil(クラスの platform: に従う)。
    /// **実効値はクラス側との合成**なので、読むときは effectivePlatform(classPlatform:) を通す
    public let platform: String?
    /// @Test(scenarioTimeout:) の秒。nil = 未指定(ScenarioHost.run が プロファイル → 既定の順に解く)
    public let scenarioTimeout: Int?
    /// @Order(n)(@RunInOrder のクラスのテストだけ。マクロ生成)
    public let order: Int?
    /// @RequiresDevice / @ExcludesDevice のクラスとテストの和(マクロ生成。無ければ nil)
    public let deviceRequirements: DeviceRequirementSet?
    /// テストクラスの新規インスタンスを作ってメソッドを呼ぶクロージャ(マクロ生成)。
    /// @Sendable だが捕捉するのは常にクロージャ内で新規生成したインスタンスだけ
    /// (TestClassMacro.swift 参照)なので、テストクラス自体を Sendable にする必要は無い
    public let run: @Sendable () -> Void

    public init(name: String, title: String, deleted: Bool = false, draft: Bool = false,
                platform: String? = nil, scenarioTimeout: Int? = nil,
                order: Int? = nil,
                deviceRequirements: DeviceRequirementSet? = nil,
                run: @escaping @Sendable () -> Void) {
        self.name = name
        self.title = title
        self.deleted = deleted
        self.draft = draft
        self.platform = platform
        self.scenarioTimeout = scenarioTimeout
        self.order = order
        self.deviceRequirements = deviceRequirements
        self.run = run
    }

    /// メソッド側 ?? クラス側。どちらも無ければ nil(= 両OS対応 = run の既定 platform で走る)
    public func effectivePlatform(classPlatform: String?) -> String? {
        platform ?? classPlatform
    }
}

/// テストクラス(@TestClass)のメタデータ
public struct FTTestClassDescriptor {
    public let className: String
    /// "ios" / "android" / nil(両OS対応)
    public let platform: String?
    public let scenarios: [FTScenarioDescriptor]
    /// クラスの tearDownDevice()(マクロ生成。無ければ nil)。シナリオの子では走らせず、デバイスの仕事が
    /// 終わった後に親が `--device-teardown-only` の専用の子で呼ぶ(ScenarioHost.runDeviceTearDowns)。
    /// 非 nil の間、各シナリオの子は親へ deviceTearDown "declared" を申告する
    public let tearDownDevice: (@Sendable () -> Void)?
    /// クラスが beforeAll() を持つか(マクロ生成)。親が一覧(`ScenarioInfo.beforeAll`)で知り、その run で
    /// このクラスの beforeAll が終わるまで他のデバイスでこのクラスのシナリオを起動しない
    public let hasBeforeAll: Bool
    /// クラスの afterAll()(マクロ生成。無ければ nil)。シナリオの子では走らせず、run の全デバイスの仕事が終わった後に
    /// 親が `--after-all-only` の専用の子で run × クラスで1回呼ぶ(ScenarioHost.runAfterAlls)。
    /// 非 nil の間、各シナリオの子は親へ afterAll "declared" を申告する
    public let afterAll: (@Sendable () -> Void)?
    /// @RunOnSingleMachine / @RunOnSingleDevice / @RunInOrder(マクロ生成。無ければ nil)
    public let placement: ClassPlacement?
    /// ステップの直前・行末に書いたソースコメント(マクロ生成。無ければ nil)。実行ログの表示に使う
    public let describeCommands: FTDescribeCommands?

    public init(className: String, platform: String? = nil,
                scenarios: [FTScenarioDescriptor],
                tearDownDevice: (@Sendable () -> Void)? = nil,
                hasBeforeAll: Bool = false,
                afterAll: (@Sendable () -> Void)? = nil,
                placement: ClassPlacement? = nil,
                describeCommands: FTDescribeCommands? = nil) {
        self.className = className
        self.platform = platform
        self.scenarios = scenarios
        self.tearDownDevice = tearDownDevice
        self.hasBeforeAll = hasBeforeAll
        self.afterAll = afterAll
        self.placement = placement
        self.describeCommands = describeCommands
    }

    /// 子の `list --json` が親へ渡す1クラス分の行(親は `ScenarioHost.list` でこれを decode する)
    public var scenarioInfos: [ScenarioInfo] {
        scenarios.map { scenario in
            ScenarioInfo(id: "\(className).\(scenario.name)", title: scenario.title,
                         platform: scenario.effectivePlatform(classPlatform: platform),
                         scenarioTimeout: scenario.scenarioTimeout,
                         deleted: scenario.deleted, draft: scenario.draft, beforeAll: hasBeforeAll,
                         placement: placement, order: scenario.order,
                         deviceRequirements: scenario.deviceRequirements)
        }
    }
}

/// クラスのソースファイルの「行番号 → コメント」(@TestClass マクロがコンパイル時にクラス本体のコメントから作る)。
/// 行番号はステップの呼び出し位置(`#line`)と同じ数え方 = 文の先頭トークンの行。
/// `file` はマクロ展開位置の `#filePath` 相当。ステップの file とは FTDriveCore.recordStep が同じ相対化を通して比べる
/// (クラスの外 = 別ファイルの extension・共通関数のステップは、`@DescribeCommands` を付けたものだけ引ける。DR-273)
/// `depthByLine`: 行番号 → ブロックの入れ子の深さ(実行ログ・レポートの字下げ。0 の行は載らない。数え方は DescribeCommandCollector.depths)
public struct FTDescribeCommands: Sendable {
    public let file: String
    public let byLine: [Int: String]
    public let depthByLine: [Int: Int]
    /// コメントが2文以上を覆う範囲(DR-275): 行 → 範囲の id・id → 表示の行(範囲の最後の文の行)。`DescribeCommandCollector.coverage`
    public let rangeByLine: [Int: Int]
    public let displayByRange: [Int: Int]
    /// 入れ子の範囲の外の範囲(id → 外の id)
    public let parentByRange: [Int: Int]
    /// `describeCommand` の範囲の id(コメントは実行時の文字列)
    public let dynamicRanges: Set<Int>
    /// id → 範囲が終わる行(ブロックの閉じ括弧まで)・関数の本体の行の範囲(開始 → 終了)。実行時が「この範囲はもう終わった」と言えるのは、範囲と同じ関数の中で
    /// 終わりの行より後ろのステップだけ(呼んだ別の関数の中・表示の行のブロックの中では閉じない)。無ければ表示の行・同じ関数として扱う
    public let endByRange: [Int: Int]
    public let functionSpans: [Int: Int]
    /// 1行でつないだ DSL のコマンドの行 → 最後に走るコマンドの名前(実行ログはその行を最後のコマンドで1行に出す。`DescribeCommandCollector.Coverage`)
    public let chainTailByLine: [Int: String]
    /// 鎖に同じコマンド名が2回以上入る行(`tap("#a").tap()`)→ 鎖のコマンド数。`chainTailByLine` の行だけ
    public let chainLengthByLine: [Int: Int]
    /// Swift の if 文(else if / else の連なり)ごとの表(DR-284)。実行ログ・レポートの見出しの行を記録する材料。`DescribeCommandCollector.IfChain`
    public let ifChains: [FTIfChain]

    public init(file: String, byLine: [Int: String], depthByLine: [Int: Int] = [:],
                rangeByLine: [Int: Int] = [:], displayByRange: [Int: Int] = [:], parentByRange: [Int: Int] = [:],
                endByRange: [Int: Int] = [:], functionSpans: [Int: Int] = [:], dynamicRanges: Set<Int> = [],
                chainTailByLine: [Int: String] = [:], chainLengthByLine: [Int: Int] = [:], ifChains: [FTIfChain] = []) {
        self.file = file
        self.byLine = byLine
        self.depthByLine = depthByLine
        self.rangeByLine = rangeByLine
        self.displayByRange = displayByRange
        self.parentByRange = parentByRange
        self.dynamicRanges = dynamicRanges
        self.endByRange = endByRange
        self.functionSpans = functionSpans
        self.chainTailByLine = chainTailByLine
        self.chainLengthByLine = chainLengthByLine
        self.ifChains = ifChains
    }
}

/// if 文の1つの枝(`else` は condition が空)。行はソースの行番号(ステップの `#line` と同じ数え方)
public struct FTIfBranch: Sendable, Equatable {
    public let condition: String
    /// 本体の最初の文の行〜最後の文の最後の行
    public let start: Int
    public let end: Int
    /// 本体に、ステップを記録する DSL のコマンドがある
    public let hasCommands: Bool
    /// 枝が走れば必ずステップが記録される(偽だった else の無い if の検出は全部の枝でこれが立つときだけ。マクロの `IfBranch.surelyRecords`)
    public let surelyRecords: Bool
    /// 本体にループがある(同じ枝の中で行が戻っても入り直しと見なさない)
    public let containsLoop: Bool

    public init(condition: String, start: Int, end: Int, hasCommands: Bool, surelyRecords: Bool? = nil, containsLoop: Bool = false) {
        self.condition = condition; self.start = start; self.end = end; self.hasCommands = hasCommands
        self.surelyRecords = surelyRecords ?? hasCommands; self.containsLoop = containsLoop
    }
}

/// Swift の if 文(else if / else の連なり全体)。実行時は、どの枝の本体の行のステップが記録されたかで走った枝を決める
public struct FTIfChain: Sendable, Equatable {
    /// 最初の `if` の行(見出しの行の字下げ・出入りの控えの鍵)
    public let line: Int
    /// if 文全体の最後の行
    public let end: Int
    /// 囲む本体(節のクロージャを含む)の開き / 閉じの波括弧の行。偽だった if(中のステップが記録されない)は、この本体の中で if より後ろの
    /// ステップが記録されたことで検出する(ブロックの途中へは飛び込めない = 後ろが走ったなら if を通った)
    public let scopeStart: Int
    public let scopeEnd: Int
    /// if の直前のコメント(無ければ条件のソースで出す)
    public let comment: String?
    public let hasFinalElse: Bool
    public let branches: [FTIfBranch]
    /// if 文より後ろ・同じ本体の中のループの本体の行の範囲(後ろのループの周で行が戻っても次の通過と見なさない。if を囲むループは含めない)
    public let laterLoops: [ClosedRange<Int>]
    /// 行の範囲だけでは走った枝を決められない形(最初 / 最後の行を外の文と共有・1行の枝に入れ子 / 2文)。見出しを出さない
    public let sharesLine: Bool
    /// if が複数回通りうる本体の中(ループ・@Test でない関数)。false なら同じ行の同名コマンドは次の通過でなく同じ通過の続き
    public let repeatable: Bool

    public init(line: Int, end: Int, scopeStart: Int, scopeEnd: Int, comment: String? = nil, hasFinalElse: Bool, branches: [FTIfBranch],
                laterLoops: [ClosedRange<Int>] = [], sharesLine: Bool = false, repeatable: Bool = false) {
        self.laterLoops = laterLoops; self.sharesLine = sharesLine; self.repeatable = repeatable
        self.line = line; self.end = end; self.scopeStart = scopeStart; self.scopeEnd = scopeEnd; self.comment = comment
        self.hasFinalElse = hasFinalElse; self.branches = branches
    }
}

/// @TestClass が生成する conformance。手書きでの適合も可能(マクロはこの糖衣)
public protocol FTTestClassDefinition {
    static var ftDescriptor: FTTestClassDescriptor { get }
}

/// objc ランタイム発見用の基底クラス。@TestClass が __FTReg_<クラス名> サブクラスを生成する
open class FTScenarioRegistration: NSObject {
    open class var descriptor: FTTestClassDescriptor {
        fatalError("override FTScenarioRegistration.descriptor")
    }
}

/// `@RunHooks` のクラスのメタデータ(マクロ生成)。親は `--run-hook before|after` の専用の子でだけ呼ぶ
/// (シナリオの子・一覧の子では呼ばない)
public struct FTRunHooksDescriptor {
    public let className: String
    /// クラスの beforeRun()(無ければ nil)
    public let beforeRun: (@Sendable () -> Void)?
    /// クラスの afterRun()(無ければ nil)
    public let afterRun: (@Sendable () -> Void)?

    public init(className: String,
                beforeRun: (@Sendable () -> Void)? = nil,
                afterRun: (@Sendable () -> Void)? = nil) {
        self.className = className
        self.beforeRun = beforeRun
        self.afterRun = afterRun
    }
}

/// @RunHooks が生成する conformance。手書きでの適合も可能(マクロはこの糖衣)
public protocol FTRunHooksDefinition {
    static var ftRunHooksDescriptor: FTRunHooksDescriptor { get }
}

/// objc ランタイム発見用の基底クラス。`@DescribeCommands` が付けた関数・extension ごとに1つ派生を生成する(DR-273)。
/// `FTScenarioRegistration` とは別の基底 = シナリオの一覧には載らない
open class FTDescribeCommandsRegistration: NSObject {
    open class var describeCommands: FTDescribeCommands {
        fatalError("override FTDescribeCommandsRegistration.describeCommands")
    }
}

/// objc ランタイム発見用の基底クラス。@RunHooks が __FTRunHooksReg_<クラス名> サブクラスを生成する。
/// `FTScenarioRegistration` とは別の基底 = シナリオの一覧には載らない
open class FTRunHooksRegistration: NSObject {
    open class var descriptor: FTRunHooksDescriptor {
        fatalError("override FTRunHooksRegistration.descriptor")
    }
}

public enum ScenarioDiscovery {
    /// プロセスに読み込まれた全クラスのうち、`base` の派生クラスを返す。
    /// 重要: 未実現(unrealized)クラスへメッセージを送ると壊れるクラスがあるため、
    /// 判定は class_getSuperclass の C API 走査のみで行う(isSubclass(of:) 等は使わない)。
    private static func subclasses(of base: AnyClass) -> [AnyClass] {
        var count: UInt32 = 0
        guard let listPtr = objc_copyClassList(&count) else { return [] }
        defer { free(UnsafeMutableRawPointer(listPtr)) }
        let buffer = UnsafeBufferPointer(start: listPtr, count: Int(count))

        var result: [AnyClass] = []
        for cls in buffer {
            var superclass: AnyClass? = class_getSuperclass(cls)
            while let s = superclass {
                if s == base {
                    result.append(cls)
                    break
                }
                superclass = class_getSuperclass(s)
            }
        }
        return result
    }

    public static func allTestClasses() -> [FTTestClassDescriptor] {
        subclasses(of: FTScenarioRegistration.self)
            .compactMap { ($0 as? FTScenarioRegistration.Type)?.descriptor }
            .sorted { $0.className < $1.className }
    }

    /// `@RunHooks` のクラス(クラス名の順)。**1つに絞る検査はここではしない**(一覧の段 = `list --json` の `runHooks` と
    /// `--run-hook` の入口が数える)
    public static func allRunHooks() -> [FTRunHooksDescriptor] {
        subclasses(of: FTRunHooksRegistration.self)
            .compactMap { ($0 as? FTRunHooksRegistration.Type)?.descriptor }
            .sorted { $0.className < $1.className }
    }

    /// `@DescribeCommands` の表(ファイルの順)。`@TestClass` の表とは別にランタイムが合わせて引く
    public static func allDescribeCommands() -> [FTDescribeCommands] {
        subclasses(of: FTDescribeCommandsRegistration.self)
            .compactMap { ($0 as? FTDescribeCommandsRegistration.Type)?.describeCommands }
            .sorted { $0.file < $1.file }
    }

    /// ID(クラス名.メソッド名)でシナリオを探す。クラス名のみでシナリオが 1 つならそれを返す
    public static func find(id: String) -> (testClass: FTTestClassDescriptor, scenario: FTScenarioDescriptor)? {
        let classes = allTestClasses()
        for testClass in classes {
            for scenario in testClass.scenarios
            where "\(testClass.className).\(scenario.name)" == id {
                return (testClass, scenario)
            }
        }
        if let testClass = classes.first(where: { $0.className == id }),
           testClass.scenarios.count == 1 {
            return (testClass, testClass.scenarios[0])
        }
        return nil
    }
}
