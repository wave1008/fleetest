import SwiftUI

/// A14: スクロールの無いシート(全開・下へ払うと閉じる)。中身は下へ寄せてシートより背を高くし、先頭の行 `#row_ov_00` が
/// 画面の上端を 30pt またぐ(木には居るが上が見切れる)。シートの中に送れる容器は無い(罠として残す)。
struct OverflowSheetScreen: View {
    @State private var result = "overflow=none"
    @State private var open = false

    private static let rowHeight: CGFloat = 60
    private static let overshoot: CGFloat = 30
    private static let firstRowHeight: CGFloat = 60

    var body: some View {
        VStack(spacing: 0) {
            EchoArea {
                TaggedText(tag: "txt_overflow_result", text: result)
                TaggedText(tag: "txt_overflow_sheet", text: open ? "sheet=open" : "sheet=closed")
            }
            Button("シートを開く") { open = true }
                .accessibilityIdentifier("btn_open_overflow")
                .padding()
            Spacer(minLength: 0)
        }
        .screenTitleTag("はみ出すシート")
        .sheet(isPresented: $open) {
            GeometryReader { geo in
                // 中身の高さ = シートの高さ + シートの上端の y + overshoot → 先頭の行の上端が画面の上端より overshoot 上に来る
                let total = geo.size.height + geo.frame(in: .global).minY + Self.overshoot
                VStack(spacing: 0) {
                    row(0)
                    Color.clear.frame(height: max(0, total - Self.firstRowHeight - 5 * Self.rowHeight))
                    ForEach(1..<6, id: \.self) { row($0) }
                }
                .frame(width: geo.size.width, height: total)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
            }
            .presentationDetents([.large])
        }
    }

    private func row(_ i: Int) -> some View {
        let name = "row_ov_\(Tags.two(i))"
        return Button { result = "overflow=\(name)" } label: {
            Text("はみ出し \(Tags.two(i))")
                .frame(maxWidth: .infinity)
                .frame(height: i == 0 ? Self.firstRowHeight : Self.rowHeight)
                .background(Color.blue.opacity(0.15))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(name)
    }
}
