// @TestClass(platform:) の実装。
// - extension ロール: FTTestClassDefinition conformance と ftDescriptor(@Test メソッドの一覧)を生成
// - peer ロール: objc ランタイム発見用の登録クラス __FTReg_<クラス名> を生成
// マクロは糖衣であり、生成物は FTDSL の普通のプロトコル conformance +クラス。手書きでも同じものが書ける。

import SwiftDiagnostics
import SwiftSyntax
import SwiftSyntaxBuilder
import SwiftSyntaxMacros

struct FTDSLDiagnostic: DiagnosticMessage {
    let message: String
    let diagnosticID: MessageID
    let severity: DiagnosticSeverity

    init(_ message: String, id: String, severity: DiagnosticSeverity = .error) {
        self.message = message
        self.diagnosticID = MessageID(domain: "FTDSLMacros", id: id)
        self.severity = severity
    }
}

public struct TestClassMacro {

    /// @Test が付いたメソッドの情報
    struct ScenarioMethod {
        let name: String
        /// @Test の第1引数(文字列リテラル式をそのまま転写)。省略時は nil
        let titleExpr: String?
        /// @Test(platform:) の引数式(verbatim 転写)。省略時は nil = クラス側に従う
        let platformExpr: String?
        /// @Test(scenarioTimeout:) の引数式(verbatim 転写)。省略時は nil。整数リテラルの 0 以下は展開前に弾く
        let scenarioTimeoutExpr: String?
        /// メソッドに @Deleted が付いている(クラス側の @Deleted は展開時に OR する)
        let deleted: Bool
        /// メソッドに @Draft が付いている(クラス側の @Draft は展開時に OR する)
        let draft: Bool
        /// @Order(n) の引数式(verbatim 転写)。無ければ nil
        let orderExpr: String?
        /// @Order の引数式のノード(重複・欠落の診断位置)
        let orderNode: ExprSyntax?
        /// 欠落の診断位置(メソッド名)
        let nameNode: Syntax
        /// メソッドの @RequiresDevice / @ExcludesDevice(クラス側との和は展開時に取る)
        let deviceDeclaration: DeviceDeclaration
    }

    /// 属性リストに @Deleted(FTDSL.Deleted も可)が含まれるか
    static func hasDeleted(_ attributes: AttributeListSyntax) -> Bool {
        attributes.contains { attr in
            guard let attrSyntax = attr.as(AttributeSyntax.self) else { return false }
            let name = attrSyntax.attributeName.trimmedDescription
            return name == "Deleted" || name.hasSuffix(".Deleted")
        }
    }

    /// 属性リストに @Draft(FTDSL.Draft も可)が含まれるか
    static func hasDraft(_ attributes: AttributeListSyntax) -> Bool {
        attributes.contains { attr in
            guard let attrSyntax = attr.as(AttributeSyntax.self) else { return false }
            let name = attrSyntax.attributeName.trimmedDescription
            return name == "Draft" || name.hasSuffix(".Draft")
        }
    }

    /// 同一クラス内に「引数なし・非async・非throws」の指定名メソッドがあるか
    /// (beforeAll / afterAll / beforeEach / afterEach / setUpDevice / tearDownDevice のライフサイクル検出。基底クラスからの継承は見ない = 同じクラスに書く)
    static func hasLifecycleMethod(_ name: String, in declaration: some DeclGroupSyntax) -> Bool {
        declaration.memberBlock.members.contains { member in
            guard let fn = member.decl.as(FunctionDeclSyntax.self), fn.name.text == name else {
                return false
            }
            return fn.signature.parameterClause.parameters.isEmpty
                && fn.signature.effectSpecifiers == nil
        }
    }

    /// 改名前のライフサイクル名(`setUp` / `tearDown`)。**普通のメソッドとして黙って呼ばれなくなる**
    /// (コンパイルエラーにならない)ので、ここで名指しする
    static let renamedLifecycle: [String: String] = ["setUp": "beforeEach", "tearDown": "afterEach"]

    static func diagnoseRenamedLifecycle(in declaration: some DeclGroupSyntax,
                                         context: some MacroExpansionContext) {
        for member in declaration.memberBlock.members {
            guard let fn = member.decl.as(FunctionDeclSyntax.self),
                  let renamed = renamedLifecycle[fn.name.text],
                  fn.signature.parameterClause.parameters.isEmpty else { continue }
            context.diagnose(Diagnostic(
                node: Syntax(fn.name),
                message: FTDSLDiagnostic(
                    "\(fn.name.text)() is never called: the per-test hook is \(renamed)()"
                        + " — rename it to func \(renamed)()",
                    id: "renamed-lifecycle", severity: .warning)))
        }
    }

    /// `hasLifecycleMethod` が対象にするライフサイクル名(async / throws の食い違いの診断用)
    static let lifecycleNames: Set<String> = ["beforeAll", "afterAll", "beforeEach", "afterEach",
                                              "setUpDevice", "tearDownDevice"]

    /// async / throws のライフサイクルは**黙って呼ばれない**(`hasLifecycleMethod` が対象外にする)。
    /// @Test は同じ形をコンパイルエラーにするので、ここも名指しの警告にする
    static func diagnoseEffectfulLifecycle(in declaration: some DeclGroupSyntax,
                                           context: some MacroExpansionContext) {
        for member in declaration.memberBlock.members {
            guard let fn = member.decl.as(FunctionDeclSyntax.self),
                  lifecycleNames.contains(fn.name.text),
                  fn.signature.parameterClause.parameters.isEmpty,
                  fn.signature.effectSpecifiers != nil else { continue }
            context.diagnose(Diagnostic(
                node: Syntax(fn.name),
                message: FTDSLDiagnostic(
                    "\(fn.name.text)() is never called: lifecycle methods must not be async or throws"
                        + " — remove the effect specifier",
                    id: "effectful-lifecycle", severity: .warning)))
        }
    }

    /// 収集(`scenarioMethods`・`hasLifecycleMethod`)は型の直下のメンバーだけを見るので、`#if` の中の宣言は登録されない
    /// (コンパイルは通る)。条件は評価せず、`dropped` に当たる宣言があれば名指しする
    static func diagnoseConditionalMembers(in declaration: some DeclGroupSyntax,
                                           context: some MacroExpansionContext,
                                           dropped: (FunctionDeclSyntax) -> Bool) {
        func walk(_ members: MemberBlockItemListSyntax, conditional: Bool) {
            for member in members {
                if let config = member.decl.as(IfConfigDeclSyntax.self) {
                    for clause in config.clauses {
                        if case .decls(let inner)? = clause.elements { walk(inner, conditional: true) }
                    }
                } else if conditional, let fn = member.decl.as(FunctionDeclSyntax.self), dropped(fn) {
                    context.diagnose(Diagnostic(
                        node: Syntax(fn.name),
                        message: FTDSLDiagnostic(
                            "\(fn.name.text)() is inside #if, so it is not registered and never runs"
                                + " — declare it outside #if (put the condition inside the method body)",
                            id: "conditional-member-ignored", severity: .warning)))
                }
            }
        }
        walk(declaration.memberBlock.members, conditional: false)
    }

    /// `#if` の中にあると落ちる @TestClass のメンバー(@Test とライフサイクル)
    static func isRegisteredTestClassMember(_ fn: FunctionDeclSyntax) -> Bool {
        lifecycleNames.contains(fn.name.text) || fn.attributes.contains { attr in
            guard let name = attr.as(AttributeSyntax.self)?.attributeName.trimmedDescription else { return false }
            return name == "Test" || name.hasSuffix(".Test")
        }
    }

    /// 型宣言のメンバーから @Test メソッドを収集する
    static func scenarioMethods(in declaration: some DeclGroupSyntax,
                                context: some MacroExpansionContext) -> [ScenarioMethod] {
        var result: [ScenarioMethod] = []
        for member in declaration.memberBlock.members {
            guard let fn = member.decl.as(FunctionDeclSyntax.self) else { continue }
            var titleExpr: String?
            var platformExpr: String?
            var scenarioTimeoutExpr: String?
            var isScenario = false
            var orderArgument: ExprSyntax?
            for attr in fn.attributes {
                guard let attrSyntax = attr.as(AttributeSyntax.self) else { continue }
                let name = attrSyntax.attributeName.trimmedDescription
                if name == "Order" || name.hasSuffix(".Order") {
                    orderArgument = attrSyntax.arguments?.as(LabeledExprListSyntax.self)?.first?.expression
                }
                guard name == "Test" || name.hasSuffix(".Test") else { continue }
                isScenario = true
                guard let args = attrSyntax.arguments?.as(LabeledExprListSyntax.self) else { continue }
                for arg in args {
                    // title はラベル無しの第1引数、platform はラベル付き
                    switch arg.label?.text {
                    case nil: titleExpr = arg.expression.trimmedDescription
                    case "platform": platformExpr = arg.expression.trimmedDescription
                    case "scenarioTimeout":
                        scenarioTimeoutExpr = arg.expression.trimmedDescription
                        if let seconds = integerLiteralValue(arg.expression), seconds <= 0 {
                            context.diagnose(Diagnostic(
                                node: Syntax(arg.expression),
                                message: FTDSLDiagnostic(
                                    "@Test scenarioTimeout must be a positive number of seconds (got \(seconds))",
                                    id: "scenario-timeout-non-positive")))
                        }
                    default: break
                    }
                }
            }
            guard isScenario else { continue }

            // シナリオメソッドは「引数なし・非async・非throws」のみサポート
            let sig = fn.signature
            let hasParams = !sig.parameterClause.parameters.isEmpty
            let hasEffects = sig.effectSpecifiers != nil
            if hasParams || hasEffects {
                context.diagnose(Diagnostic(
                    node: Syntax(fn.name),
                    message: FTDSLDiagnostic(
                        "@Test methods must take no arguments and be neither async nor throws: func \(fn.name.text)()",
                        id: "scenario-signature")))
                continue
            }
            result.append(ScenarioMethod(name: fn.name.text, titleExpr: titleExpr,
                                         platformExpr: platformExpr,
                                         scenarioTimeoutExpr: scenarioTimeoutExpr,
                                         deleted: hasDeleted(fn.attributes),
                                         draft: hasDraft(fn.attributes),
                                         orderExpr: orderArgument?.trimmedDescription,
                                         orderNode: orderArgument,
                                         nameNode: Syntax(fn.name),
                                         deviceDeclaration: parseDeviceDeclaration(fn.attributes, context: context)))
        }
        return result
    }

    /// 整数リテラル(`-5` 含む)の値。リテラルでない式は nil(検査しない = verbatim 転写)
    static func integerLiteralValue(_ expr: ExprSyntax) -> Int? {
        if let literal = expr.as(IntegerLiteralExprSyntax.self) {
            return Int(String(literal.literal.text.filter { $0 != "_" }))
        }
        if let prefix = expr.as(PrefixOperatorExprSyntax.self), prefix.operator.text == "-",
           let literal = prefix.expression.as(IntegerLiteralExprSyntax.self),
           let value = Int(String(literal.literal.text.filter { $0 != "_" })) {
            return -value
        }
        return nil
    }

    /// @TestClass(platform: "...") の引数式を取り出す(式は verbatim 転写)。省略時は "nil"
    static func platformArgument(of node: AttributeSyntax) -> String {
        if let args = node.arguments?.as(LabeledExprListSyntax.self) {
            for arg in args where arg.label?.text == "platform" {
                return arg.expression.trimmedDescription
            }
        }
        return "nil"
    }

    static func requireClass(_ declaration: some DeclGroupSyntax,
                             node: AttributeSyntax,
                             context: some MacroExpansionContext) -> ClassDeclSyntax? {
        guard let cls = declaration.as(ClassDeclSyntax.self) else {
            context.diagnose(Diagnostic(
                node: Syntax(node),
                message: FTDSLDiagnostic("@TestClass can only be attached to a class", id: "not-a-class")))
            return nil
        }
        return cls
    }
}

// MARK: - extension ロール(conformance + ftDescriptor)

extension TestClassMacro: ExtensionMacro {
    public static func expansion(
        of node: AttributeSyntax,
        attachedTo declaration: some DeclGroupSyntax,
        providingExtensionsOf type: some TypeSyntaxProtocol,
        conformingTo protocols: [TypeSyntax],
        in context: some MacroExpansionContext
    ) throws -> [ExtensionDeclSyntax] {
        guard let cls = requireClass(declaration, node: node, context: context) else { return [] }
        // 既に手書きで conformance 済みならマクロは何も足さない
        guard !protocols.isEmpty else { return [] }

        let className = cls.name.text
        let platform = platformArgument(of: node)
        let methods = scenarioMethods(in: declaration, context: context)
        // 診断は extension ロールの1箇所だけで出す(peer ロールでも出すと同じ警告が2回出る)
        diagnoseRenamedLifecycle(in: declaration, context: context)
        diagnoseEffectfulLifecycle(in: declaration, context: context)
        diagnoseConditionalMembers(in: declaration, context: context, dropped: isRegisteredTestClassMember)
        SharedStateDiagnostics.diagnose(
            SharedStateDiagnostics.findings(in: declaration, className: className,
                                            testMethods: Set(methods.map(\.name))),
            in: context)
        // クラスに @Deleted が付いていれば全シナリオが削除済み扱い
        let classDeleted = hasDeleted(cls.attributes)
        // クラスに @Draft が付いていれば全シナリオが実装中扱い
        let classDraft = hasDraft(cls.attributes)

        // beforeAll/setUpDevice/beforeEach/afterEach があれば run クロージャに織り込む。ftRunBeforeAll/ftRunSetUpDevice/ftRunBeforeEach/ftRunAfterEach で
        // 包むのは記録のセクション分けと、失敗時の扱い(beforeEach 失敗=シナリオ中断 / afterEach=失敗後も実行)のため。
        // setUpDevice を走らせるかは実行時に親が決める(ftRunSetUpDevice が core.runSetUpDevice を見る)。
        // beforeAll も同じ(ftRunBeforeAll が core.runBeforeAll を見る。run 全体で1回)。
        // 順序は beforeAll → setUpDevice → beforeEach → 本体 → afterEach
        let hasBeforeAll = hasLifecycleMethod("beforeAll", in: declaration)
        let hasSetUpDevice = hasLifecycleMethod("setUpDevice", in: declaration)
        let hasBeforeEach = hasLifecycleMethod("beforeEach", in: declaration)
        let hasAfterEach = hasLifecycleMethod("afterEach", in: declaration)
        // tearDownDevice はシナリオの run クロージャに入れない(親が専用の子で呼ぶ。Descriptors.swift の欄)
        let hasTearDownDevice = hasLifecycleMethod("tearDownDevice", in: declaration)
        let tearDownDeviceArg = hasTearDownDevice
            ? ",\n            tearDownDevice: { let ftInstance = \(className)(); "
              + "FTDSL.ftRunTearDownDevice { ftInstance.tearDownDevice() } }"
            : ""
        // afterAll も run クロージャに入れない(親が run の最後に専用の子で呼ぶ。Descriptors.swift の欄)
        let afterAllArg = hasLifecycleMethod("afterAll", in: declaration)
            ? ",\n            afterAll: { let ftInstance = \(className)(); "
              + "FTDSL.ftRunAfterAll { ftInstance.afterAll() } }"
            : ""
        let placement = diagnoseClassPlacement(cls, methods: methods, classPlatformExpr: platform, context: context)
        diagnoseDevicePlacement(placement: placement, methods: methods, context: context)
        let classDevices = parseDeviceDeclaration(cls.attributes, context: context)
        let placementArg = placement.map { ",\n            placement: .\($0.rawValue)" } ?? ""
        let describeCommandsArg = describeCommandsArgument(in: declaration, context: context)
        let entries = methods.map { m in
            let deletedArg = (classDeleted || m.deleted) ? "\n                deleted: true," : ""
            let draftArg = (classDraft || m.draft) ? "\n                draft: true," : ""
            // ライフサイクル無しのときは 1 式のまま(生成コードを増やさない)
            var body = "\(className)().\(m.name)()"
            if hasBeforeAll || hasSetUpDevice || hasBeforeEach || hasAfterEach {
                body = "let ftInstance = \(className)(); "
                if hasBeforeAll { body += "FTDSL.ftRunBeforeAll { ftInstance.beforeAll() }; " }
                if hasSetUpDevice { body += "FTDSL.ftRunSetUpDevice { ftInstance.setUpDevice() }; " }
                if hasBeforeEach { body += "FTDSL.ftRunBeforeEach { ftInstance.beforeEach() }; " }
                body += "ftInstance.\(m.name)()"
                if hasAfterEach { body += "; FTDSL.ftRunAfterEach { ftInstance.afterEach() }" }
            }
            let platformArg = m.platformExpr.map { "\n                platform: \($0)," } ?? ""
            let timeoutArg = m.scenarioTimeoutExpr.map { "\n                scenarioTimeout: \($0)," } ?? ""
            let orderArg = (placement == .inOrder ? m.orderExpr : nil).map { "\n                order: \($0)," } ?? ""
            let deviceArg = deviceRequirementsArg(class: classDevices, method: m, context: context) ?? ""
            return """
                        FTDSL.FTScenarioDescriptor(
                            name: \(literalString(m.name)),
                            title: \(m.titleExpr ?? "\"\""),\(deletedArg)\(draftArg)\(platformArg)\(timeoutArg)\(orderArg)\(deviceArg)
                            run: { \(body) }),
            """
        }.joined(separator: "\n")

        let ext = try ExtensionDeclSyntax(
            """
            extension \(type.trimmed): FTDSL.FTTestClassDefinition {
                public static var ftDescriptor: FTDSL.FTTestClassDescriptor {
                    FTDSL.FTTestClassDescriptor(
                        className: \(raw: literalString(className)),
                        platform: \(raw: platform),
                        scenarios: [
            \(raw: entries)
                        ]\(raw: tearDownDeviceArg)\(raw: hasBeforeAll ? ",\n            hasBeforeAll: true" : "")\(raw: afterAllArg)\(raw: placementArg)\(raw: describeCommandsArg))
                }
            }
            """)
        return [ext]
    }

    /// `describeCommands:` 引数(コメントも入れ子も無い・位置が取れないときは空文字列 = 引数ごと省く)
    static func describeCommandsArgument(in declaration: some DeclGroupSyntax,
                                     context: some MacroExpansionContext) -> String {
        guard let table = describeCommandsTable(collectingIn: declaration.memberBlock, anchor: declaration, context: context)
        else { return "" }
        return ",\n            describeCommands: \(table)"
    }

    /// `FTDSL.FTDescribeCommands(...)` の式(@TestClass と @DescribeCommands が共有。DR-273)。表が両方空なら nil
    static func describeCommandsTable(collectingIn node: some SyntaxProtocol, anchor: some SyntaxProtocol,
                                  context: some MacroExpansionContext) -> String? {
        let coverage = DescribeCommandCollector.coverage(within: node, context: context)
        let byLine = coverage.commentByLine
        let depths = DescribeCommandCollector.depths(within: node, context: context)
        guard !byLine.isEmpty || !depths.isEmpty || !coverage.rangeByLine.isEmpty || !coverage.ifChains.isEmpty,
              let file = context.location(of: anchor, at: .afterLeadingTrivia, filePathMode: .filePath)?.file
        else { return nil }
        let entries = byLine.sorted { $0.key < $1.key }
            .map { "\($0.key): \(literalString($0.value))" }
            .joined(separator: ", ")
        let depthArg = depths.isEmpty ? "" : ", depthByLine: [" + depths.sorted { $0.key < $1.key }
            .map { "\($0.key): \($0.value)" }.joined(separator: ", ") + "]"
        func table(_ label: String, _ values: [Int: Int]) -> String {
            values.isEmpty ? "" : ", \(label): [" + values.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: ", ") + "]"
        }
        let rangeArgs = table("rangeByLine", coverage.rangeByLine) + table("displayByRange", coverage.displayByRange)
            + table("parentByRange", coverage.parentByRange) + table("endByRange", coverage.endByRange)
            + (coverage.rangeByLine.isEmpty && coverage.ifChains.isEmpty ? "" : table("functionSpans", coverage.functionSpans))
            + (coverage.dynamicRanges.isEmpty ? "" : ", dynamicRanges: [" + coverage.dynamicRanges.sorted().map(String.init).joined(separator: ", ") + "]")
            + (coverage.chainTailByLine.isEmpty ? "" : ", chainTailByLine: [" + coverage.chainTailByLine.sorted { $0.key < $1.key }
                .map { "\($0.key): \(literalString($0.value))" }.joined(separator: ", ") + "]")
            + table("chainLengthByLine", coverage.chainLengthByLine)
            + (coverage.ifChains.isEmpty ? "" : ", ifChains: [" + coverage.ifChains.map(ifChainLiteral).joined(separator: ", ") + "]")
        return "FTDSL.FTDescribeCommands(file: \(file.trimmedDescription), byLine: [\(entries.isEmpty ? ":" : entries)]\(depthArg)\(rangeArgs))"
    }

    /// `FTDSL.FTIfChain(...)` の式(if 文の見出しの表。DR-284)
    static func ifChainLiteral(_ chain: DescribeCommandCollector.IfChain) -> String {
        let branches = chain.branches.map {
            "FTDSL.FTIfBranch(condition: \(literalString($0.condition)), start: \($0.start), end: \($0.end), hasCommands: \($0.hasCommands), surelyRecords: \($0.surelyRecords), containsLoop: \($0.containsLoop))"
        }.joined(separator: ", ")
        let comment = chain.comment.map { ", comment: \(literalString($0))" } ?? ""
        let loops = chain.laterLoops.isEmpty ? "" : ", laterLoops: [" + chain.laterLoops.map { "\($0.lowerBound)...\($0.upperBound)" }.joined(separator: ", ") + "]"
        let shares = chain.sharesLine ? ", sharesLine: true" : ""
        let repeatable = chain.repeatable ? ", repeatable: true" : ""
        return "FTDSL.FTIfChain(line: \(chain.line), end: \(chain.end), scopeStart: \(chain.scopeStart), scopeEnd: \(chain.scopeEnd)\(comment), "
            + "hasFinalElse: \(chain.hasFinalElse), branches: [\(branches)]\(loops)\(shares)\(repeatable))"
    }

    /// Swift 文字列リテラルとしてエスケープする(日本語はそのまま)
    static func literalString(_ text: String) -> String {
        var escaped = ""
        for ch in text {
            switch ch {
            case "\\": escaped += "\\\\"
            case "\"": escaped += "\\\""
            case "\n": escaped += "\\n"
            default: escaped.append(ch)
            }
        }
        return "\"\(escaped)\""
    }
}

// MARK: - peer ロール(objc ランタイム発見用の登録クラス)

extension TestClassMacro: PeerMacro {
    public static func expansion(
        of node: AttributeSyntax,
        providingPeersOf declaration: some DeclSyntaxProtocol,
        in context: some MacroExpansionContext
    ) throws -> [DeclSyntax] {
        guard let cls = declaration.as(ClassDeclSyntax.self) else { return [] }
        let className = cls.name.text
        let reg: DeclSyntax =
            """
            final class __FTReg_\(raw: className): FTDSL.FTScenarioRegistration {
                override class var descriptor: FTDSL.FTTestClassDescriptor { \(raw: className).ftDescriptor }
            }
            """
        return [reg]
    }
}

// MARK: - @Test(マーカー。@TestClass 側が読むだけで何も生成しない)

public struct TestMacro: PeerMacro {
    public static func expansion(
        of node: AttributeSyntax,
        providingPeersOf declaration: some DeclSyntaxProtocol,
        in context: some MacroExpansionContext
    ) throws -> [DeclSyntax] {
        guard declaration.is(FunctionDeclSyntax.self) else {
            context.diagnose(Diagnostic(
                node: Syntax(node),
                message: FTDSLDiagnostic("@Test can only be attached to a method", id: "not-a-function")))
            return []
        }
        diagnoseMissingTestClass(node: node, context: context)
        return []
    }

    /// @Test を囲む型に @TestClass が無いと、そのテストは一覧から黙って落ちる(別のクラスがあればコンパイルも通る)。
    /// extension の中は拡張先の属性が見えず判定できないので通す(@TestClass はクラス本体のメンバーしか読まない)
    static func diagnoseMissingTestClass(node: AttributeSyntax, context: some MacroExpansionContext) {
        let enclosing = context.lexicalContext.first
        if let enclosing, enclosing.is(ExtensionDeclSyntax.self) { return }
        if let cls = enclosing?.as(ClassDeclSyntax.self), TestClassMacro.hasTestClass(cls.attributes) { return }
        context.diagnose(Diagnostic(
            node: Syntax(node),
            message: FTDSLDiagnostic(
                "@Test requires the enclosing class to have @TestClass; without it this test is silently left out"
                    + " of the scenario list. Add @TestClass to the class",
                id: "test-without-test-class")))
    }
}

// MARK: - @Deleted(論理削除マーカー。@TestClass 側が読むだけで何も生成しない)

public struct DeletedMacro: PeerMacro {
    public static func expansion(
        of node: AttributeSyntax,
        providingPeersOf declaration: some DeclSyntaxProtocol,
        in context: some MacroExpansionContext
    ) throws -> [DeclSyntax] {
        guard declaration.is(ClassDeclSyntax.self) || declaration.is(FunctionDeclSyntax.self) else {
            context.diagnose(Diagnostic(
                node: Syntax(node),
                message: FTDSLDiagnostic(
                    "@Deleted can only be attached to a test class or a @Test method",
                    id: "deleted-target")))
            return []
        }
        return []
    }
}

// MARK: - @Draft(実装中マーカー。@TestClass 側が読むだけで何も生成しない)

public struct DraftMacro: PeerMacro {
    public static func expansion(
        of node: AttributeSyntax,
        providingPeersOf declaration: some DeclSyntaxProtocol,
        in context: some MacroExpansionContext
    ) throws -> [DeclSyntax] {
        guard declaration.is(ClassDeclSyntax.self) || declaration.is(FunctionDeclSyntax.self) else {
            context.diagnose(Diagnostic(
                node: Syntax(node),
                message: FTDSLDiagnostic(
                    "@Draft can only be attached to a test class or a @Test method",
                    id: "draft-target")))
            return []
        }
        return []
    }
}
