import SwiftUI

/// A17: id の無い入力欄が隙間なく縦に並び、欄に焦点が立つと一覧ごと上へ動く画面。
/// **欄の間に隙間を入れない・欄に id を付けない・動く量は「欄の高さの半分より大きく、高さ以下」にする** ——
/// どれかを崩すと、叩いた時点の枠へ隣の欄の中心が入る形(この画面が確かめる形)が消える
struct ShiftedFieldsScreen: View {
    /// 文字 28pt の欄の枠は高さ 約34pt(木に出る枠は文字の高さだけ。`.frame(height:)` で広げると欄の間が空く)
    private static let fontSize: CGFloat = 28
    private static let lift: CGFloat = 24
    private static let names = ["項目 甲", "項目 乙", "項目 丙"]

    @State private var values = ["", "", ""]
    @State private var sameNames = false
    @FocusState private var focus: Int?

    var body: some View {
        VStack(spacing: 0) {
            Text("shifted=" + values.map { $0.isEmpty ? "-" : $0 }.joined(separator: "|"))
                .accessibilityIdentifier("txt_shifted_result")
                .frame(height: 60)
            Button("同じ名前にする") { sameNames = true }
                .accessibilityIdentifier("btn_shifted_same_names")
                .frame(height: 60)
            Spacer().frame(height: 60)
            VStack(spacing: 0) {
                ForEach(0..<3, id: \.self) { i in
                    TextField(sameNames ? "同じ名前" : Self.names[i], text: $values[i])
                        .focused($focus, equals: i)
                        .font(.system(size: Self.fontSize))
                }
            }
            .offset(y: focus == nil ? 0 : -Self.lift)
            Spacer()
        }
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .padding(.horizontal, 24)
        .ignoresSafeArea(.keyboard)
        .screenTitleTag("動く入力欄")
    }
}
