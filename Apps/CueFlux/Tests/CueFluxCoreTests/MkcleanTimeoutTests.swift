import XCTest
@testable import CueFluxCore

final class MkcleanTimeoutTests: XCTestCase {
    private func script(_ body: String) throws -> String {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("mkclean-stub")
        try Data(("#!/bin/sh\n" + body).utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url.path
    }

    private func runner(path: String, stall: TimeInterval, drain: TimeInterval) -> ProcessMkcleanRunner {
        ProcessMkcleanRunner(executable: path, timeouts: MkcleanTimeouts(stall: stall, drain: drain))
    }

    private func run(_ runner: ProcessMkcleanRunner) async throws -> MkcleanRunResult {
        try await runner.run(
            input: URL(fileURLWithPath: "/tmp/in.mkv"),
            output: URL(fileURLWithPath: "/tmp/out.mkv"),
            onProgress: { _ in }
        )
    }

    func testSilentProcessIsStoppedAfterTheStallLimit() async throws {
        let path = try script("sleep 30\n")
        let started = Date()
        do {
            _ = try await run(runner(path: path, stall: 0.6, drain: 0.5))
            XCTFail("expected MkcleanStalled")
        } catch {
            XCTAssertTrue(error is MkcleanStalled)
        }
        XCTAssertLessThan(Date().timeIntervalSince(started), 5)
    }

    func testSteadyProgressIsNeverStalled() async throws {
        let path = try script(
            """
            i=0
            while [ "$i" -lt 8 ]; do
              printf 'Progress 1/1: %d%%\\n' "$i" >&2
              sleep 0.2
              i=$((i+1))
            done
            """
        )
        let result = try await run(runner(path: path, stall: 0.8, drain: 0.5))
        XCTAssertEqual(result.status, 0)
    }

    func testCancelStopsChildProcesses() async throws {
        let started = Date()
        let path = try script(
            """
            HB="$(dirname "$0")/hb"
            (i=0; while true; do echo $i >> "$HB"; i=$((i+1)); sleep 0.1; done) &
            wait
            """
        )
        let heartbeat = URL(fileURLWithPath: path).deletingLastPathComponent().appendingPathComponent("hb")
        let active = runner(path: path, stall: 30, drain: 0.5)
        let task = Task {
            try await active.run(
                input: URL(fileURLWithPath: "/tmp/in.mkv"),
                output: URL(fileURLWithPath: "/tmp/out.mkv"),
                onProgress: { _ in }
            )
        }
        let deadline = Date().addingTimeInterval(3)
        while !FileManager.default.fileExists(atPath: heartbeat.path), Date() < deadline {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: heartbeat.path))
        task.cancel()
        let outcome = await task.result
        guard case .failure(let error) = outcome else {
            XCTFail("expected cancellation")
            return
        }
        XCTAssertTrue(error is CancellationError)
        try await Task.sleep(nanoseconds: 500_000_000)
        let first = fileSize(heartbeat.path)
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertEqual(first, fileSize(heartbeat.path))
        XCTAssertLessThan(Date().timeIntervalSince(started), 6)
    }

    func testChildOfTheStalledProcessIsAlsoStopped() async throws {
        let path = try script(
            """
            HB="$(dirname "$0")/hb"
            (i=0; while true; do echo $i >> "$HB"; i=$((i+1)); sleep 0.1; done) &
            wait
            """
        )
        let heartbeat = URL(fileURLWithPath: path).deletingLastPathComponent().appendingPathComponent("hb")
        do {
            _ = try await run(runner(path: path, stall: 0.6, drain: 0.5))
            XCTFail("expected MkcleanStalled")
        } catch {
            XCTAssertTrue(error is MkcleanStalled)
        }
        try await Task.sleep(nanoseconds: 500_000_000)
        let first = fileSize(heartbeat.path)
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertEqual(first, fileSize(heartbeat.path))
    }

    func testTimedOutFailureWording() async throws {
        let failure = OptimizeFailure.timedOut()
        XCTAssertEqual(failure.tag, "Timed out")
        XCTAssertEqual(
            failure.detail,
            "mkclean made no progress for 10 minutes, so CueFlux stopped it. The original wasn't changed."
        )
        let defaults = MkcleanTimeouts()
        XCTAssertEqual(defaults.stall, 600)
        XCTAssertEqual(defaults.drain, 30)
    }

    private func fileSize(_ path: String) -> Int {
        guard let size = try? FileManager.default.attributesOfItem(atPath: path)[.size] else { return 0 }
        if let number = size as? NSNumber { return number.intValue }
        if let value = size as? Int { return value }
        return 0
    }
}
