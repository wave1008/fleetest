import SwiftUI
import UIKit

// 飛び越し witness(契約 E2EAppCMP/docs/ui-contract.md「飛び越し画面」の iOS 版)。**xcuitest モードで効く**:
//  - XCUITest の枠なしの払いは `app.swipeUp()` = アプリの中央から払う → 容器を画面の中央に置く(上下の Spacer が 1:1)
//  - 1本は慣性で容器(160pt)の端から端まで流れ、`#jrow_05` / `#jrow_06` は前向きのどの読みにも居ない
//  - **容器の見えている帯の外の行を a11y の木から外す**(`exposeOnlyRowsInView`)。木が見えている行だけになる一覧(Android の
//    RecyclerView と同じ形)。UITableView は帯の外のセルも木に載せ、セルの a11y を切っても表が行の要素を出し続けて、最初の読みから
//    `#jrow_05` が居た(実測)ので、素の UIScrollView に行のボタンを並べる。CMP の iOS も容器の外の行が木に残る
//  - inapp-boost モードの送りは慣性が無く容器の半分ずつ進むので、行を飛ばさずに前向きで見つける(こちらでは witness にならない)
// 行高 56pt は契約の下限
private let jumpContainerHeight: CGFloat = 160

struct JumpScreen: View {
    @State private var selected = "-"
    @State private var held = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TaggedText(tag: Tags.txtJumpSelected, text: "jumped=\(selected)")
            Spacer(minLength: 0)
            JumpScrollView(selected: $selected, held: held)
                .frame(height: jumpContainerHeight)
            Spacer(minLength: 0)
        }
        .padding(16)
        // 重ねて置く = 容器の位置(画面の中央)を動かさない
        .overlay(alignment: .bottom) {
            TaggedButton(tag: Tags.btnHoldScroll, label: held ? "スクロールを戻す" : "スクロールを止める") { held.toggle() }
                .padding(16)
        }
    }
}

/// 行のボタンの上から始めたドラッグも一覧が引き取る(UITableView / UICollectionView と同じ)。素の UIScrollView は UIControl の
/// タッチを奪わないので、押してから動かすドラッグ(逆走査のゆっくりしたドラッグ)がボタンに留まり1pt も動かない(実測)
private final class RowScrollView: UIScrollView {
    override func touchesShouldCancel(in view: UIView) -> Bool { true }
}

private struct JumpScrollView: UIViewRepresentable {
    @Binding var selected: String
    /// 読み込み中・会員限定などでアプリが一覧を止めた形(`isScrollEnabled = false`。中身は枠より大きいまま)
    let held: Bool

    func makeUIView(context: Context) -> UIScrollView {
        let scroll = RowScrollView()
        scroll.accessibilityIdentifier = Tags.listJump
        scroll.delegate = context.coordinator
        for n in 1...Tags.jumpRowCount {
            let row = UIButton(type: .system)
            row.setTitle(Tags.jrowLabel(n), for: .normal)
            row.contentHorizontalAlignment = .leading
            row.accessibilityIdentifier = Tags.jrow(n)
            row.accessibilityLabel = Tags.jrowLabel(n)
            row.tag = n
            row.isAccessibilityElement = false  // 並べる(`layout`)までは枠が 0 = 見えている帯に居ない
            row.accessibilityElementsHidden = true
            row.addTarget(context.coordinator, action: #selector(Coordinator.tapped(_:)), for: .touchUpInside)
            scroll.addSubview(row)
            context.coordinator.rows.append(row)
        }
        return scroll
    }

    func updateUIView(_ uiView: UIScrollView, context: Context) {
        context.coordinator.selected = $selected
        uiView.isScrollEnabled = !held
        // 幅は SwiftUI が決めた後に分かる = ここで並べ直す(行高 56pt・縦に詰める)
        DispatchQueue.main.async { context.coordinator.layout(uiView) }
    }

    func makeCoordinator() -> Coordinator { Coordinator(selected: $selected) }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        var selected: Binding<String>
        var rows: [UIButton] = []
        init(selected: Binding<String>) { self.selected = selected }

        func layout(_ scroll: UIScrollView) {
            let width = scroll.bounds.width
            for (i, row) in rows.enumerated() { row.frame = CGRect(x: 16, y: CGFloat(i) * 56, width: width - 32, height: 56) }
            scroll.contentSize = CGSize(width: width, height: CGFloat(rows.count) * 56)
            exposeOnlyRowsInView(scroll)
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) { exposeOnlyRowsInView(scrollView) }

        /// 見えている帯に一部でも掛かる行だけを a11y の木に出す
        func exposeOnlyRowsInView(_ scroll: UIScrollView) {
            for row in rows {
                let inView = row.frame.intersects(scroll.bounds)
                row.isAccessibilityElement = inView
                row.accessibilityElementsHidden = !inView
            }
        }

        @objc func tapped(_ sender: UIButton) { selected.wrappedValue = Tags.jrow(sender.tag) }
    }
}
