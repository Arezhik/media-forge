import XCTest
@testable import CueFluxMojaveCore

final class VolumeReadGateTests: XCTestCase {
    func testKindMapsToSlots() {
        XCTAssertNil(VolumeReadSlots.count(for: .ssd))
        XCTAssertEqual(VolumeReadSlots.count(for: .hdd), 1)
        XCTAssertEqual(VolumeReadSlots.count(for: .network), 1)
        XCTAssertEqual(VolumeReadSlots.count(for: .unknown), 1)
        XCTAssertEqual(VolumeReadSlots.capped(2, kind: .ssd), 2)
        XCTAssertEqual(VolumeReadSlots.capped(2, kind: .hdd), 1)
        XCTAssertEqual(VolumeReadSlots.capped(2, kind: .network), 1)
        XCTAssertEqual(VolumeReadSlots.capped(2, kind: .unknown), 1)
        XCTAssertEqual(VolumeReadSlots.capped(1, kind: .ssd), 1)
    }

    func testDecisionLogLineNamesKindAndSlots() {
        let slow = VolumeReadDecision(identity: VolumeIdentity(key: "/Volumes/Scratch", kind: .hdd))
        XCTAssertEqual(slow.logLine, "read gate volume /Volumes/Scratch kind hdd slots 1")
        let fast = VolumeReadDecision(identity: VolumeIdentity(key: "internal", kind: .ssd))
        XCTAssertEqual(fast.logLine, "read gate volume internal kind ssd slots unlimited")
        let share = VolumeReadDecision(identity: VolumeIdentity(key: "/Volumes/NAS", kind: .network))
        XCTAssertEqual(share.slots, 1)
        XCTAssertEqual(VolumeReadDecision(identity: VolumeIdentity(key: "x", kind: .unknown)).slots, 1)
    }

    func testLogLinesAreOnePerVolume() {
        let classifier = MapVolumeClassifier(entries: [
            .init(prefix: "/slow", identity: VolumeIdentity(key: "slow", kind: .hdd)),
            .init(prefix: "/fast", identity: VolumeIdentity(key: "fast", kind: .ssd))
        ])
        let lines = VolumeReadLog.lines(
            for: ["/slow/a.mkv", "/slow/b.mkv", "/fast/c.mkv"],
            classifier: classifier
        )
        XCTAssertEqual(lines, [
            "read gate volume slow kind hdd slots 1",
            "read gate volume fast kind ssd slots unlimited"
        ])
    }

    func testSystemClassifierIsUnknownOffMac() {
        let identity = SystemVolumeClassifier().classify("/tmp/movie.mkv")
        #if os(macOS)
        XCTAssertFalse(identity.key.isEmpty)
        #else
        XCTAssertEqual(identity.kind, .unknown)
        XCTAssertEqual(identity.key, "/tmp")
        #endif
    }

    func testHDDNetworkAndUnknownSerialize() {
        for kind in [VolumeKind.hdd, .network, .unknown] {
            let maxSeen = overlap(kind: kind, paths: ["/disk/a.mkv", "/disk/b.mkv"])
            XCTAssertEqual(maxSeen, 1, "\(kind) allowed \(maxSeen) overlapping reads")
        }
    }

    func testSSDAllowsParallelReads() {
        let maxSeen = overlap(kind: .ssd, paths: ["/ssd/a.mkv", "/ssd/b.mkv"])
        XCTAssertEqual(maxSeen, 2)
    }

    func testSeparateVolumesStayIndependent() {
        let classifier = MapVolumeClassifier(entries: [
            .init(prefix: "/one", identity: VolumeIdentity(key: "one", kind: .hdd)),
            .init(prefix: "/two", identity: VolumeIdentity(key: "two", kind: .hdd))
        ])
        let maxSeen = overlap(classifier: classifier, paths: ["/one/a.mkv", "/two/b.mkv"])
        XCTAssertEqual(maxSeen, 2)
    }

    func testSlotReleasedWhenTheBodyThrows() {
        let gate = gate(kind: .hdd)
        let probe = OverlapProbe()
        let group = DispatchGroup()
        group.enter()
        Thread {
            do {
                try gate.withPermit(for: "/disk/a.mkv") {
                    probe.enter()
                    Thread.sleep(forTimeInterval: 0.05)
                    probe.leave()
                    throw ProbeFailure()
                }
            } catch is ProbeFailure {
            } catch {
                XCTFail("unexpected \(error)")
            }
            group.leave()
        }.start()
        group.enter()
        Thread {
            Thread.sleep(forTimeInterval: 0.02)
            try? gate.withPermit(for: "/disk/b.mkv") {
                probe.enter()
                probe.leave()
            }
            group.leave()
        }.start()
        group.wait()
        let snapshot = probe.snapshot()
        XCTAssertEqual(snapshot.maxSeen, 1)
        XCTAssertEqual(snapshot.entries, 2)
    }

    func testSlotReleasedWhenTheHolderReturns() {
        let gate = gate(kind: .network)
        let probe = OverlapProbe()
        let hold = DispatchSemaphore(value: 0)
        let group = DispatchGroup()
        group.enter()
        Thread {
            try? gate.withPermit(for: "/disk/a.mkv") {
                probe.enter()
                hold.wait()
                probe.leave()
            }
            group.leave()
        }.start()
        XCTAssertTrue(waitUntil(seconds: 2) { probe.snapshot().entries >= 1 })
        group.enter()
        Thread {
            try? gate.withPermit(for: "/disk/b.mkv") {
                probe.enter()
                probe.leave()
            }
            group.leave()
        }.start()
        Thread.sleep(forTimeInterval: 0.05)
        XCTAssertEqual(probe.snapshot().entries, 1)
        hold.signal()
        group.wait()
        let snapshot = probe.snapshot()
        XCTAssertEqual(snapshot.maxSeen, 1)
        XCTAssertEqual(snapshot.entries, 2)
    }

    func testWaitersRunOneAtATimeAfterTheHolderReturns() {
        let gate = gate(kind: .unknown)
        let probe = OverlapProbe()
        let hold = DispatchSemaphore(value: 0)
        let group = DispatchGroup()
        group.enter()
        Thread {
            try? gate.withPermit(for: "/disk/a.mkv") {
                probe.enter()
                hold.wait()
                probe.leave()
            }
            group.leave()
        }.start()
        XCTAssertTrue(waitUntil(seconds: 2) { probe.snapshot().entries >= 1 })
        for path in ["/disk/b.mkv", "/disk/c.mkv"] {
            group.enter()
            Thread {
                try? gate.withPermit(for: path) {
                    probe.enter()
                    Thread.sleep(forTimeInterval: 0.02)
                    probe.leave()
                }
                group.leave()
            }.start()
        }
        Thread.sleep(forTimeInterval: 0.05)
        XCTAssertEqual(probe.snapshot().entries, 1)
        hold.signal()
        group.wait()
        let snapshot = probe.snapshot()
        XCTAssertEqual(snapshot.maxSeen, 1)
        XCTAssertEqual(snapshot.current, 0)
        XCTAssertEqual(snapshot.entries, 3)
    }

    private func overlap(kind: VolumeKind, paths: [String]) -> Int {
        overlap(classifier: classifier(kind), paths: paths)
    }

    private func overlap(classifier: any VolumeClassifier, paths: [String]) -> Int {
        let gate = VolumeReadGate(classifier: classifier)
        let probe = OverlapProbe()
        let group = DispatchGroup()
        for path in paths {
            group.enter()
            Thread {
                try? gate.withPermit(for: path) {
                    probe.enter()
                    Thread.sleep(forTimeInterval: 0.08)
                    probe.leave()
                }
                group.leave()
            }.start()
        }
        group.wait()
        return probe.snapshot().maxSeen
    }

    private func gate(kind: VolumeKind) -> VolumeReadGate {
        VolumeReadGate(classifier: classifier(kind))
    }

    private func classifier(_ kind: VolumeKind) -> MapVolumeClassifier {
        MapVolumeClassifier(entries: [
            .init(prefix: "/disk", identity: VolumeIdentity(key: "disk", kind: kind)),
            .init(prefix: "/ssd", identity: VolumeIdentity(key: "ssd", kind: kind))
        ])
    }

    private func waitUntil(seconds: Double, _ ready: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if ready() { return true }
            Thread.sleep(forTimeInterval: 0.005)
        }
        return ready()
    }
}

private struct ProbeFailure: Error {}

private final class OverlapProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var current = 0
    private var maxSeen = 0
    private var entries = 0

    func enter() {
        lock.lock()
        current += 1
        entries += 1
        maxSeen = max(maxSeen, current)
        lock.unlock()
    }

    func leave() {
        lock.lock()
        current = max(0, current - 1)
        lock.unlock()
    }

    func snapshot() -> (current: Int, maxSeen: Int, entries: Int) {
        lock.lock()
        defer { lock.unlock() }
        return (current, maxSeen, entries)
    }
}
