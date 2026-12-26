import XCTest
@testable import FTCore

final class FDLineReaderTests: XCTestCase {

    private func makePipe() -> (read: Int32, write: Int32) {
        var fds: [Int32] = [0, 0]
        XCTAssertEqual(pipe(&fds), 0)
        let r = fds[0]
        addTeardownBlock { close(r) }
        return (r, fds[1])
    }

    private func send(_ bytes: [UInt8], to fd: Int32) {
        XCTAssertEqual(Foundation.write(fd, bytes, bytes.count), bytes.count)
    }

    /// 複数行が一度に届く・空行・CRLF・改行の無い最後の行・EOF
    func testSplitsBufferedLinesAndReturnsTheUnterminatedTail() {
        let p = makePipe()
        send(Array("a\nb\r\n\nlast".utf8), to: p.write)
        close(p.write)
        let reader = FDLineReader(fd: p.read)
        XCTAssertEqual([reader.next(), reader.next(), reader.next(), reader.next()], ["a", "b", "", "last"])
        XCTAssertNil(reader.next())
        XCTAssertNil(reader.next())
    }

    /// 1行が分割して届く(多バイト文字の途中でも切れる)
    func testJoinsALineThatArrivesInPieces() {
        let p = makePipe()
        let bytes = Array("{\"cmd\":\"再開\"}\n".utf8)
        let reader = FDLineReader(fd: p.read)
        let done = expectation(description: "line")
        let got = LockedValue<String?>(nil)
        Thread {
            got.value = reader.next()
            done.fulfill()
        }.start()
        for byte in bytes {
            send([byte], to: p.write)
            usleep(1000)
        }
        wait(for: [done], timeout: 5)
        close(p.write)
        XCTAssertEqual(got.value, "{\"cmd\":\"再開\"}")
        XCTAssertNil(reader.next())
    }

    /// fd を移した後も、移す前に届いていた行を読める。元の fd は即 EOF
    func testReadsFromTheMovedDescriptor() {
        let p = makePipe()
        send(Array("one\n".utf8), to: p.write)
        let moved = WorkQueueStdin.move(p.read)
        defer { close(moved) }
        XCTAssertNotEqual(moved, p.read)
        XCTAssertEqual(fcntl(moved, F_GETFD) & FD_CLOEXEC, FD_CLOEXEC)
        XCTAssertNil(FDLineReader(fd: p.read).next())
        close(p.write)
        XCTAssertEqual(FDLineReader(fd: moved).next(), "one")
    }
}
