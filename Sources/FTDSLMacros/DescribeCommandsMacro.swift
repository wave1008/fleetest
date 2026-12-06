// `@DescribeCommands`(DR-273): 関数の本体のステップのコメントを、@TestClass と同じ規則(DescribeCommandCollector)で集め、
// objc ランタイムで見つかる登録クラス(FTDSL.FTDescribeCommandsRegistration の派生)に載せる。ランタイムはファイルと行で引くので、
// どのテストから呼ばれても出る。名前は `__FTDescribeCommands_<関数名>`(トップレベルの peer は任意の名前を作れない)=
// 登録クラスは関数の隣(型の中なら入れ子の型)に置かれるので、同じ型の中・トップレベルの同名の関数2つに付けると重複してコンパイルエラー(docs の制約)。コメントも入れ子も無ければ何も生成しない。
// 置ける場所は限られる(unsupportedContext・notGeneric の doc)。**extension には付けられない**(実測: peer は extension に付くが、生成できる名前が無い = prefixed は型名を覆わず・extension も生成できない。
// member の役割を足すと今度は関数に付けられない = Swift は宣言した全ての役割が付けた場所で使えることを求める)

import SwiftDiagnostics
import SwiftSyntax
import SwiftSyntaxMacros

public struct DescribeCommandsMacro: PeerMacro {

    static let classPrefix = "__FTDescribeCommands_"

    public static func expansion(
        of node: AttributeSyntax,
        providingPeersOf declaration: some DeclSyntaxProtocol,
        in context: some MacroExpansionContext
    ) throws -> [DeclSyntax] {
        guard let fn = declaration.as(FunctionDeclSyntax.self) else {
            diagnoseTarget(node, context)
            return []
        }
        guard let body = fn.body else { return [] }
        if let place = unsupportedContext(context) {
            context.diagnose(Diagnostic(
                node: Syntax(node),
                message: FTDSLDiagnostic(
                    "@DescribeCommands cannot be used inside \(place) (its comments would never be found at run time); "
                        + "move the func to a non-generic type, an extension of one, or the top level",
                    id: "describecommands-placement")))
            return []
        }
        let name = classPrefix + fn.name.text.replacingOccurrences(of: "`", with: "")
        return registration(named: name, collectingIn: body, anchor: declaration, context: context).map { [$0] } ?? []
    }

    /// 登録クラスが実行時に見つからない場所か(囲む宣言から分かる分だけ。いちばん内側から外へ)。許すのはトップレベルと、ジェネリックでない
    /// struct / class / enum / actor / extension の中だけ。ジェネリックな型の中は登録クラスもジェネリックになり、関数・クロージャ等の中は
    /// ローカルな型になり、どちらも objc ランタイムの一覧に載らない = コメントが黙って出ない(実測)。プロトコルの中・プロトコルの extension は型を置けない
    static func unsupportedContext(_ context: some MacroExpansionContext) -> String? {
        for decl in context.lexicalContext {
            if let ext = decl.as(ExtensionDeclSyntax.self) {
                if ext.genericWhereClause != nil { return "an extension with a where clause" }
                continue
            }
            let clause: GenericParameterClauseSyntax?
            if let d = decl.as(StructDeclSyntax.self) { clause = d.genericParameterClause }
            else if let d = decl.as(ClassDeclSyntax.self) { clause = d.genericParameterClause }
            else if let d = decl.as(EnumDeclSyntax.self) { clause = d.genericParameterClause }
            else if let d = decl.as(ActorDeclSyntax.self) { clause = d.genericParameterClause }
            else if decl.is(ProtocolDeclSyntax.self) { return "a protocol" }
            else { return "a func, closure or other local scope" }
            if clause != nil { return "a generic type" }
        }
        return nil
    }

    private static func registration(named name: String, collectingIn node: some SyntaxProtocol,
                                     anchor: some SyntaxProtocol,
                                     context: some MacroExpansionContext) -> DeclSyntax? {
        guard let table = TestClassMacro.describeCommandsTable(collectingIn: node, anchor: anchor, context: context)
        else { return nil }
        // `notGeneric`: ジェネリックな文脈(囲む宣言から見分けられなかった型パラメータの無い extension 等)では登録クラスもジェネリックになり、
        // objc ランタイムの一覧に載らず黙ってコメントが出ない。static の保存プロパティはジェネリックな型に置けないのでコンパイルで止まる
        // (`@objc(名前)` で止める形は、利用者のファイルが Foundation を import しないと使えないので採らない)
        return """
            final class \(raw: name): FTDSL.FTDescribeCommandsRegistration {
                static let notGeneric = 0
                override class var describeCommands: FTDSL.FTDescribeCommands {
                    \(raw: table)
                }
            }
            """
    }

    private static func diagnoseTarget(_ node: AttributeSyntax, _ context: some MacroExpansionContext) {
        context.diagnose(Diagnostic(
            node: Syntax(node),
            message: FTDSLDiagnostic("@DescribeCommands can only be attached to a func declaration "
                                     + "(for an extension, attach it to each func inside it)",
                                     id: "describecommands-target")))
    }
}
