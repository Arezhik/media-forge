import XCTest
@testable import CueFluxMojaveCore

final class MkcleanStallTimeoutTests: XCTestCase {
    private func script(_ body: String) throws -> String {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mkclean-stall-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("fake-mkclean.sh")
        try ("#!/bin/sh\n" + body + "\n").write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url.path
    }

    private func runner(_ path: String, stall: TimeInterval, drain: TimeInterval) -> ProcessMkcleanRunner {
        ProcessMkcleanRunner(executable: path, timeouts: MkcleanTimeouts(stall: stall, drain: drain))
    }

    func testSilentProcessIsStoppedAfterTheStallLimit() throws {
        let path = try script("sleep 30")
        let started = Date()
        XCTAssertThrowsError(
            try runner(path, stall: 0.6, drain: 0.5).run(
                input: URL(fileURLWithPath: "/tmp/in.mkv"),
                output: URL(fileURLWithPath: "/tmp/out.mkv"),
                onProgress: { _ in }
            )
        ) { error in
            XCTAssertTrue(error is MkcleanStalled)
        }
        XCTAssertLessThan(Date().timeIntervalSince(started), 10)
    }

    func testSteadyProgressIsNeverStalled() throws {
        let path = try script("i=0; while [ $i -lt 8 ]; do printf 'Progress 1/1: %d%%\\n' $((i * 10)) >&2; sleep 0.2; i=$((i + 1)); done")
        let result = try runner(path, stall: 0.8, drain: 0.5).run(
            input: URL(fileURLWithPath: "/tmp/in.mkv"),
            output: URL(fileURLWithPath: "/tmp/out.mkv"),
            onProgress: { _ in }
        )
        XCTAssertEqual(result.status, 0)
    }

    func testTimedOutFailureWording() {
        let failure = OptimizeFailure.timedOut()
        XCTAssertEqual(failure.tag, "Timed out")
        XCTAssertEqual(
            failure.detail,
            "mkclean made no progress for 10 minutes, so CueFlux stopped it. The original wasn't changed."
        )
    }

    func testDefaultTimeouts() {
        XCTAssertEqual(MkcleanTimeouts().stall, 600)
        XCTAssertEqual(MkcleanTimeouts().drain, 30)
    }
}
