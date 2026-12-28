// `compile-ocr`(Vision の認識器のコンパイルキャッシュを同じプロセス名でコミットさせるコンパイル)を
// **機械で同時に 1 本**に抑える。複数の機械に跨る profile では親が別プロセスになり、run の
// 経路を通るたびに 1 本ずつ起きて 3 本が同じキャッシュを競ってコンパイルしていた(実測)。
// 鍵はプロセス名(= キャッシュの鍵と同じ)。flock は所有プロセスが死ねば自動で外れるので、
// 途中で殺されても次のコンパイルを永久に塞がない。

import Foundation

public enum OCRModelCompileLock {
    /// **待つ版**: 別のコンパイル(compile-ocr)がコンパイル中ならその完了まで待ってから取る。
    /// シナリオ実行プロセスの探りが使う —— 待たずに自分でもコンパイルすると、8 レーンぶんの
    /// プロセスが同じモデルを同時にコンパイルして CPU を奪い合い、しかも自分の分はコミットされない。
    /// 待てば compile-ocr のコミット直後に 0.2 秒で読める。**協調スレッドプールの上で呼ばない**
    /// (ブロックする。呼び手は専用の Thread)
    public static func acquire(processName: String,
                               directory: URL = FileManager.default.homeDirectoryForCurrentUser
                                   .appendingPathComponent(".fleetest", isDirectory: true)) -> FileHandle? {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("ocr-compile-\(processName).lock")
        let fd = open(url.path, O_WRONLY | O_CREAT | O_NOFOLLOW, 0o644)
        guard fd >= 0 else { return nil }
        guard flock(fd, LOCK_EX) == 0 else { close(fd); return nil }
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    /// `compile-ocr` 用: 最大 `cap` 待つ(尽きたら nil)。**すぐ諦めない** —— シナリオのプロセスが鍵を持っていると諦めた子が即終了し、
    /// run の始めの待ちが素通りして、終わる前に死ぬシナリオどうしが毎回ゼロからコンパイルし続けた(1つの run の間、1度もコミットされなかった)。
    /// 待つのは `LOCK_EX` のスレッド(非ブロックの繰り返しでは、並んで待っているシナリオに毎回先を越される)。尽きた後に取れた鍵はその場で閉じる
    public static func acquire(processName: String, waitingUpTo cap: Duration,
                               directory: URL = FileManager.default.homeDirectoryForCurrentUser
                                   .appendingPathComponent(".fleetest", isDirectory: true)) -> FileHandle? {
        let slot = LockedValue<(handle: FileHandle?, gaveUp: Bool)>((nil, false))
        let done = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            let handle = acquire(processName: processName, directory: directory)
            let late = slot.withLock { state in
                if !state.gaveUp { state.handle = handle }
                return state.gaveUp
            }
            if late { try? handle?.close() }
            done.signal()
        }
        _ = done.wait(timeout: .now() + DurationConversion.seconds(cap))
        return slot.withLock { state in
            state.gaveUp = true
            return state.handle
        }
    }

    /// 取れたら開いたままの FileHandle(閉じるまで保持)。取れなければ nil = 別のコンパイルが走っている
    public static func tryAcquire(processName: String,
                                  directory: URL = FileManager.default.homeDirectoryForCurrentUser
                                      .appendingPathComponent(".fleetest", isDirectory: true)) -> FileHandle? {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("ocr-compile-\(processName).lock")
        // **`FileManager.createFile` を使わない** —— 既存のパスに書くと別の inode に置き換わり、
        // 先客の flock(旧 inode に付いている)と衝突しなくなる(テストで踏んだ)。
        // O_CREAT | O_NOFOLLOW は既存ファイルをそのまま開く
        let fd = open(url.path, O_WRONLY | O_CREAT | O_NOFOLLOW, 0o644)
        guard fd >= 0 else { return nil }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            close(fd)
            return nil
        }
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }
}
