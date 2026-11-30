import SwiftUI

/// A13: 行の列(非スクロール)の上に、行 03 の上端から 24 下へ浮いたボタンを重ねる。ボタンは行の子にしない(罠として残す)。
struct PartialScreen: View {
    @State private var result = "partial=none"

    private static let rowHeight: CGFloat = 56
    private static let gap: CGFloat = 8
    private static let top: CGFloat = 16

    var body: some View {
        VStack(spacing: 0) {
            EchoArea { TaggedText(tag: "txt_partial_result", text: result) }
            ZStack(alignment: .topLeading) {
                VStack(spacing: Self.gap) {
                    ForEach(0..<6, id: \.self) { i in
                        let name = "row_q_\(Tags.two(i))"
                        Button { result = "partial=\(name)" } label: {
                            Text("行 Q\(Tags.two(i))")
                                .frame(maxWidth: .infinity)
                                .frame(height: Self.rowHeight)
                                .background(Color.green.opacity(0.2))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier(name)
                    }
                }
                .padding(.top, Self.top)
                Button { result = "partial=cover" } label: {
                    Text("覆うボタン")
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(Color.orange.opacity(0.6))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
                .offset(y: Self.top + 3 * (Self.rowHeight + Self.gap) + 24)
                .accessibilityIdentifier("btn_partial_cover")
            }
            Spacer(minLength: 0)
        }
        .screenTitleTag("半分覆われた行")
    }
}
