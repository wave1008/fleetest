/// in-app が**何も送らずに**断り、XCUITest へもまだ何も送っていない手の途中で、宣言された割り込みが見えた。
/// 受けるのは `executeActionRetryingUndelivered` だけ
struct DeclaredInterruptionBeforeSend: Error {}
