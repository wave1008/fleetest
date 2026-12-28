import SwiftUI

/// A18: 1桁ずつ別の入力欄に分かれ、1文字入るたびにアプリが焦点を次の欄へ進める画面。
/// **長さを1文字に切り詰めない** —— 切り詰めると、打ち終えた欄へ戻って追記した誤りが結果に出ない
struct DigitFieldsScreen: View {
    @State private var values = ["", "", "", ""]
    @FocusState private var focus: Int?

    var body: some View {
        VStack(spacing: 24) {
            Text("digits=" + values.map { $0.isEmpty ? "-" : $0 }.joined(separator: "|"))
                .accessibilityIdentifier("txt_digit_result")
            HStack(spacing: 12) {
                ForEach(0..<4, id: \.self) { i in
                    TextField("", text: $values[i])
                        .textFieldStyle(.roundedBorder)
                        .focused($focus, equals: i)
                        .accessibilityIdentifier("field_digit_\(i + 1)")
                        .onChange(of: values[i]) { old, new in
                            if new.count > old.count, i < 3 { focus = i + 1 }
                        }
                }
            }
            Spacer()
        }
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .padding(24)
        .screenTitleTag("桁ごとの入力欄")
    }
}
