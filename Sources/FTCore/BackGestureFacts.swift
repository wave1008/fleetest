// in-app dylib に単体でコンパイルされる(InAppBridge/build.sh・BridgeSourceSet.inApp)= FTCore の他の型を使わない

import Foundation

/// in-app ブリッジの GET /backgesture の応答(InAppBridge/Sources/InAppBridge.swift handleBackGesture)。
/// **事実だけ**(判定は FTCore.BackGestureVerdict = ホスト側)。見える窓の中の UINavigationController と、左端を含む
/// UIScreenEdgePanGestureRecognizer(サブクラスを含む)を列挙する。XCUITest ブリッジには無い(404 = 答えられない)
public struct BackGestureFactsResponse: Codable, Equatable, Sendable {
    public struct Stack: Codable, Equatable, Sendable {
        /// viewControllers.count
        public var depth: Int
        /// interactivePopGestureRecognizer.isEnabled
        public var popEnabled: Bool
        public init(depth: Int, popEnabled: Bool) { self.depth = depth; self.popEnabled = popEnabled }
    }
    public struct EdgeRecognizer: Codable, Equatable, Sendable {
        public var enabled: Bool
        /// `stacks` の添字。そのスタックの interactivePopGestureRecognizer そのもの、または delegate が同じオブジェクト
        /// (= そのスタックの pop を裁く認識器。react-native-screens は自前の認識器の delegate を pop と同じスタックのビューにする)。
        /// どのスタックにも結び付かなければ nil
        public var stack: Int?
        public init(enabled: Bool, stack: Int?) { self.enabled = enabled; self.stack = stack }
    }
    public var stacks: [Stack]
    public var leftEdgeRecognizers: [EdgeRecognizer]
    /// FlutterViewController が居る(Flutter は戻る身振りを UIKit の認識器の外 = Dart 側で裁くので、UIKit の事実から言えない)
    public var flutterSurface: Bool
    public init(stacks: [Stack], leftEdgeRecognizers: [EdgeRecognizer], flutterSurface: Bool) {
        self.stacks = stacks; self.leftEdgeRecognizers = leftEdgeRecognizers; self.flutterSurface = flutterSurface
    }
}
