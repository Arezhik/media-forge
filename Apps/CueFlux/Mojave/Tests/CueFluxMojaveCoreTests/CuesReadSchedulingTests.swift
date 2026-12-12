import XCTest
@testable import CueFluxMojaveCore

final class CuesReadSchedulingTests: XCTestCase {
    func testLimiterKeepsASingleReadInFlight() {
        let limiter = CuesReadLimiter(limit: 1)
        let box = OverlapBox()
        let group = DispatchGroup()
        for _ in 0..<4 {
            group.enter()
            Thread {
                let entered = DispatchSemaphore(value: 0)
                limiter.acquire { entered.signal() }
                entered.wait()
                box.enter()
                Thread.sleep(forTimeInterval: 0.02)
                box.leave()
                limiter.release()
                group.leave()
            }.start()
        }
        group.wait()
        XCTAssertEqual(box.maxSeen, 1)
    }

    func testNetworkVolumeReadsOneFileAtATime() {
        let box = OverlapBox()
        let scheduler = scheduler(kind: .network, key: "nas", prefix: "/Volumes/nas") { _ in
            box.enter()
            Thread.sleep(forTimeInterval: 0.04)
            box.leave()
            return CuesInspection(status: .missing)
        }
        inspectFour(scheduler, prefix: "/Volumes/nas")
        XCTAssertEqual(box.maxSeen, 1)
    }

    func testSSDVolumeReadsInParallel() {
        let box = OverlapBox()
        let scheduler = scheduler(kind: .ssd, key: "fast", prefix: "/Volumes/fast") { _ in
            box.enter()
            Thread.sleep(forTimeInterval: 0.2)
            box.leave()
            return CuesInspection(status: .missing)
        }
        inspectFour(scheduler, prefix: "/Volumes/fast")
        XCTAssertGreaterThan(box.maxSeen, 1)
    }

    func testScanLogsEachVolumeGateOnce() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("cueflux-gate-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data().write(to: root.appendingPathComponent("a.mkv"))
        try Data().write(to: root.appendingPathComponent("b.mkv"))
        let gate = VolumeReadGate(classifier: MapVolumeClassifier(entries: [
            MapVolumeClassifier.Entry(
                prefix: root.path,
                identity: VolumeIdentity(key: "nas", kind: .network)
            )
        ]))
        let scheduler = BoundedCuesReadScheduler(limit: 4, gate: gate) { _ in
            CuesInspection(status: .missing)
        }
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("cueflux-log-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        DebugLog.shared.reset()
        DebugLog.shared.configure(
            appName: "CueFlux",
            directory: directory,
            homeDirectory: "/tmp",
            timeZone: TimeZone(secondsFromGMT: 0)!
        )
        defer {
            DebugLog.shared.reset()
            try? FileManager.default.removeItem(at: directory)
        }
        let scanner = FolderScanner(scheduler: scheduler)
        let tally = ScanFileTally()
        let finished = expectation(description: "scan")
        scanner.scan(folder: root, scanChildFolders: false, onEvent: { event in
            if case .file = event { tally.add() }
        }, onFinish: { error in
            XCTAssertNil(error)
            finished.fulfill()
        })
        wait(for: [finished], timeout: 5)
        XCTAssertEqual(tally.count, 2)
        let text = DebugLog.shared.recentText()
        let line = "read gate volume nas kind network slots 1"
        XCTAssertEqual(text.components(separatedBy: line).count - 1, 1, text)
    }

    private func scheduler(
        kind: VolumeKind,
        key: String,
        prefix: String,
        read: @escaping @Sendable (URL) -> CuesInspection
    ) -> BoundedCuesReadScheduler {
        let gate = VolumeReadGate(classifier: MapVolumeClassifier(entries: [
            MapVolumeClassifier.Entry(prefix: prefix, identity: VolumeIdentity(key: key, kind: kind))
        ]))
        return BoundedCuesReadScheduler(limit: 4, gate: gate, read: read)
    }

    private func inspectFour(_ scheduler: BoundedCuesReadScheduler, prefix: String) {
        let group = DispatchGroup()
        for index in 0..<4 {
            group.enter()
            Thread {
                let done = DispatchSemaphore(value: 0)
                scheduler.inspect(URL(fileURLWithPath: "\(prefix)/file\(index).mkv")) { _ in
                    done.signal()
                }
                done.wait()
                group.leave()
            }.start()
        }
        group.wait()
    }
}

private final class ScanFileTally: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func add() {
        lock.lock()
        value += 1
        lock.unlock()
    }
}

private final class OverlapBox: @unchecked Sendable {
    private let lock = NSLock()
    private var current = 0
    private var seen = 0

    var maxSeen: Int {
        lock.lock()
        defer { lock.unlock() }
        return seen
    }

    func enter() {
        lock.lock()
        current += 1
        if current > seen { seen = current }
        lock.unlock()
    }

    func leave() {
        lock.lock()
        current -= 1
        lock.unlock()
    }
}
