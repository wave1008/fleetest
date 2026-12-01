import SwiftUI

struct ContextScreen: View {
    @State private var result = "context=none"
    @State private var note = ""

    var body: some View {
        ScreenColumn {
            TaggedText(tag: Tags.txtContextResult, text: result)
            ForEach(1...3, id: \.self) { n in
                Text("長押し行 \(n)")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Color(.secondarySystemBackground))
                    .accessibilityIdentifier(Tags.ctxRow(n))
                    .contextMenu {
                        Button("編集") { result = "context=row\(n):edit" }
                        Button("複製") { result = "context=row\(n):copy" }
                        Button("削除", role: .destructive) { result = "context=row\(n):delete" }
                    }
            }
            // キーボードを出したまま開くメニュー(台がキーボードの上に縮み、後ろの項目は台に切り取られて描かれない)
            TextField("メモ", text: $note)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier(Tags.fieldCtxNote)
            Menu("ボタンのメニュー") {
                ForEach(1...14, id: \.self) { i in
                    Button("項目 \(i)") { result = "context=menu:\(i)" }
                }
            }
            .accessibilityIdentifier(Tags.btnCtxMenu)
        }
        .screenTitleTag("長押しメニュー")
    }
}
