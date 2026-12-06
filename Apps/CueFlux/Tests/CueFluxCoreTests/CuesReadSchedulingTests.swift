import MediaCore
import XCTest
@testable import CueFluxCore

final class CuesReadSchedulingTests: XCTestCase {
    func testLimiterKeepsASingleReadInFlight() async {
        let limiter = CuesReadLimiter(limit: 1)
        let box = OverlapBox()
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<4 {
                group.addTask {
                    await limiter.acquire()
                    box.enter()
                    try? await Task.sleep(nanoseconds: 20_000_000)
                    box.leave()
                    await limiter.release()
                }
            }
        }
        XCTAssertEqual(box.maxSeen, 1)
    }

    func testNetworkVolumeReadsOneFileAtATime() async {
        let box = OverlapBox()
        let scheduler = scheduler(kind: .network, key: "nas", prefix: "/Volumes/nas") { _ in
            box.enter()
            try? await Task.sleep(nanoseconds: 40_000_000)
            box.leave()
            return CuesInspection(status: .missing)
        }
        await inspectFour(scheduler, prefix: "/Volumes/nas")
        XCTAssertEqual(box.maxSeen, 1)
    }

    func testSSDVolumeReadsInParallel() async {
        let box = OverlapBox()
        let scheduler = scheduler(kind: .ssd, key: "fast", prefix: "/Volumes/fast") { _ in
            box.enter()
            try? await Task.sleep(nanoseconds: 200_000_000)
            box.leave()
            return CuesInspection(status: .missing)
        }
        await inspectFour(scheduler, prefix: "/Volumes/fast")
        XCTAssertGreaterThan(box.maxSeen, 1)
    }

    func testScanLogsEachVolumeGateOnce() async throws {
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
        var files = 0
        for try await event in scanner.scan(folder: root, scanChildFolders: false) {
            if case .file = event { files += 1 }
        }
        XCTAssertEqual(files, 2)
        let text = DebugLog.shared.recentText()
        let line = "read gate volume nas kind network slots 1"
        XCTAssertEqual(text.components(separatedBy: line).count - 1, 1, text)
    }

    private func scheduler(
        kind: VolumeKind,
        key: String,
        prefix: String,
        read: @escaping @Sendable (URL) async -> CuesInspection
    ) -> BoundedCuesReadScheduler {
        let gate = VolumeReadGate(classifier: MapVolumeClassifier(entries: [
            MapVolumeClassifier.Entry(prefix: prefix, identity: VolumeIdentity(key: key, kind: kind))
        ]))
        return BoundedCuesReadScheduler(limit: 4, gate: gate, read: read)
    }

    private func inspectFour(_ scheduler: BoundedCuesReadScheduler, prefix: String) async {
        await withTaskGroup(of: Void.self) { group in
            for index in 0..<4 {
                group.addTask {
                    _ = await scheduler.inspect(URL(fileURLWithPath: "\(prefix)/file\(index).mkv"))
                }
            }
        }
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
