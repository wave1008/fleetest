// in-app ブリッジの応答の注記のうち、測る口だけのもの(足跡に残し、利用者の注記欄 driverFallback には載せない)。
// 書き出しの同期相手: InAppBridge/Sources/InAppBridge.swift の handleSwipe(`in-app swipe moved…`)と `FTSwipeDirection.inAppSwipeWithoutRoomNote`(`in-app swipe at the end…`)・InAppInput.m の `FTFocusedKeyboardFact`(`in-app pressEnter: focused receiver`)

enum BridgeMeasurementNote {
    static let traceOnlyPrefixes = ["in-app swipe moved", "in-app swipe at the end", "in-app pressEnter: focused receiver"]

    /// 緑の回にも毎回返る測る口の注記か(払いの注記は1本ごとに offset が違い、注記欄に載せると払った本数ぶん繋がる)。
    /// 払いの注記は払いの足跡(`scroll-search-gestures` / `scroll-gestures` の note=)に、pressEnter の注記は `press-enter-focus` に残る
    static func isTraceOnly(_ note: String) -> Bool {
        traceOnlyPrefixes.contains { note.hasPrefix($0) }
    }
}
