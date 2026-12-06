import XCTest
import MediaCore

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

    func testHDDNetworkAndUnknownSerialize() async {
        for kind in [VolumeKind.hdd, .network, .unknown] {
            let maxSeen = await overlap(kind: kind, paths: ["/disk/a.mkv", "/disk/b.mkv"])
            XCTAssertEqual(maxSeen, 1, "\(kind) allowed \(maxSeen) overlapping reads")
        }
    }

    func testSSDAllowsParallelReads() async {
        let maxSeen = await overlap(kind: .ssd, paths: ["/ssd/a.mkv", "/ssd/b.mkv"])
        XCTAssertEqual(maxSeen, 2)
    }

    func testSeparateVolumesStayIndependent() async {
        let classifier = MapVolumeClassifier(entries: [
            .init(prefix: "/one", identity: VolumeIdentity(key: "one", kind: .hdd)),
            .init(prefix: "/two", identity: VolumeIdentity(key: "two", kind: .hdd))
        ])
        let maxSeen = await overlap(classifier: classifier, paths: ["/one/a.mkv", "/two/b.mkv"])
        XCTAssertEqual(maxSeen, 2)
    }

    func testSlotReleasedWhenTheBodyThrows() async {
        let gate = gate(kind: .hdd)
        let probe = OverlapProbe()
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                do {
                    try await gate.withPermit(for: "/disk/a.mkv") {
                        await probe.enter()
                        await probe.leave()
                        throw ProbeFailure()
                    }
                } catch is ProbeFailure {
                    return
                } catch {
                    XCTFail("unexpected \(error)")
                }
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: 30_000_000)
                try? await gate.withPermit(for: "/disk/b.mkv") {
                    await probe.enter()
                    await probe.leave()
                }
            }
        }
        let snapshot = await probe.snapshot()
        XCTAssertEqual(snapshot.maxSeen, 1)
        XCTAssertEqual(snapshot.entries, 2)
    }

    func testSlotReleasedWhenTheHolderIsCancelled() async {
        let gate = gate(kind: .network)
        let probe = OverlapProbe()
        let holder = Task {
            try await gate.withPermit(for: "/disk/a.mkv") {
                await probe.enter()
                do {
                    try await Task.sleep(nanoseconds: 30_000_000_000)
                    await probe.leave()
                } catch {
                    await probe.leave()
                    throw error
                }
            }
        }
        let started = await waitUntil(seconds: 2) { await probe.snapshot().entries >= 1 }
        XCTAssertTrue(started)
        holder.cancel()
        _ = await holder.result
        let follower = Task {
            try await gate.withPermit(for: "/disk/b.mkv") {
                await probe.enter()
                await probe.leave()
            }
        }
        let finished = await waitUntil(seconds: 2) { await probe.snapshot().entries >= 2 }
        follower.cancel()
        XCTAssertTrue(finished)
        let snapshot = await probe.snapshot()
        XCTAssertEqual(snapshot.maxSeen, 1)
    }

    func testCancellingAWaiterDoesNotKeepTheSlot() async {
        let gate = gate(kind: .unknown)
        let probe = OverlapProbe()
        let release = ResumeBox()
        let holder = Task {
            try await gate.withPermit(for: "/disk/a.mkv") {
                await probe.enter()
                await release.wait()
                await probe.leave()
            }
        }
        let started = await waitUntil(seconds: 2) { await probe.snapshot().entries >= 1 }
        XCTAssertTrue(started)
        let waiter = Task {
            try await gate.withPermit(for: "/disk/b.mkv") {
                await probe.enter()
                await probe.leave()
            }
        }
        try? await Task.sleep(nanoseconds: 40_000_000)
        waiter.cancel()
        _ = await waiter.result
        release.resume()
        let follower = Task {
            try await gate.withPermit(for: "/disk/c.mkv") {
                await probe.enter()
                await probe.leave()
            }
        }
        let finished = await waitUntil(seconds: 2) { await probe.snapshot().entries >= 2 }
        holder.cancel()
        follower.cancel()
        XCTAssertTrue(finished)
        let snapshot = await probe.snapshot()
        XCTAssertEqual(snapshot.maxSeen, 1)
        XCTAssertEqual(snapshot.current, 0)
    }

    private func overlap(kind: VolumeKind, paths: [String]) async -> Int {
        await overlap(classifier: classifier(kind), paths: paths)
    }

    private func overlap(classifier: any VolumeClassifier, paths: [String]) async -> Int {
        let gate = VolumeReadGate(classifier: classifier)
        let probe = OverlapProbe()
        await withTaskGroup(of: Void.self) { group in
            for path in paths {
                group.addTask {
                    try? await gate.withPermit(for: path) {
                        await probe.enter()
                        try? await Task.sleep(nanoseconds: 80_000_000)
                        await probe.leave()
                    }
                }
            }
        }
        return await probe.snapshot().maxSeen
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

    private func waitUntil(seconds: Double, _ ready: @escaping @Sendable () async -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if await ready() { return true }
            await Task.yield()
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        return await ready()
    }
}

private struct ProbeFailure: Error {}

private actor OverlapProbe {
    private var current = 0
    private var maxSeen = 0
    private var entries = 0

    func enter() {
        current += 1
        entries += 1
        maxSeen = max(maxSeen, current)
    }

    func leave() {
        current = max(0, current - 1)
    }

    func snapshot() -> (current: Int, maxSeen: Int, entries: Int) {
        (current, maxSeen, entries)
    }
}

private final class ResumeBox: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Never>?
    private var released = false

    func wait() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            lock.lock()
            if released {
                lock.unlock()
                continuation.resume()
                return
            }
            self.continuation = continuation
            lock.unlock()
        }
    }

    func resume() {
        lock.lock()
        released = true
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        continuation?.resume()
    }
}
