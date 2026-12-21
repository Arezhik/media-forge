import XCTest
@testable import CueFluxCore

final class OptimizeRunnerTests: XCTestCase {
    func testSuccessMovesOriginalIntoOriginalsWithTheExactName() async throws {
        let root = try makeRoot()
        let original = try write(MatroskaFixture.file(cuesAtFront: false), name: "Show.mkv", in: root)
        let front = MatroskaFixture.file(cuesAtFront: true)
        let script = ScriptMkclean(payload: front)
        let events = await run([scanned(original)], originals: .folder, script: script, root: root)
        let finished = events.compactMap { event -> (Int, Int)? in
            if case let .finished(optimized, failed, _, _, _) = event { return (optimized, failed) }
            return nil
        }
        XCTAssertEqual(finished.last?.0, 1)
        XCTAssertEqual(finished.last?.1, 0)
        let kept = root.appendingPathComponent("Originals").appendingPathComponent("Show.mkv")
        XCTAssertTrue(FileManager.default.fileExists(atPath: kept.path))
        XCTAssertEqual(try Data(contentsOf: original), front)
        XCTAssertFalse(FileManager.default.fileExists(atPath: OptimizeTemp.url(beside: original).path))
        let output = try XCTUnwrap(script.outputs.first)
        XCTAssertTrue(OptimizeTemp.isSameFolder(output, as: original))
        XCTAssertFalse(script.arguments.contains { MkcleanInvocation.containsForbiddenFlag($0) })
        let inspection = CuesInspector().inspectQuiet(url: original)
        XCTAssertEqual(inspection.status, .front)
        let log = events.compactMap { event -> OptimizeLogLine? in
            if case let .log(line) = event { return line }
            return nil
        }
        XCTAssertEqual(log.first?.strategy, ReplaceKind.originals.rawValue)
        XCTAssertEqual(log.first?.result, "Optimized")
    }

    func testOriginalsNameCollisionAddsANumber() async throws {
        let root = try makeRoot()
        let original = try write(MatroskaFixture.file(cuesAtFront: false), name: "Show.mkv", in: root)
        let originals = root.appendingPathComponent("Originals", isDirectory: true)
        try FileManager.default.createDirectory(at: originals, withIntermediateDirectories: true)
        try Data("old".utf8).write(to: originals.appendingPathComponent("Show.mkv"))
        let script = ScriptMkclean(payload: MatroskaFixture.file(cuesAtFront: true))
        _ = await run([scanned(original)], originals: .folder, script: script, root: root)
        XCTAssertTrue(FileManager.default.fileExists(atPath: originals.appendingPathComponent("Show.mkv").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: originals.appendingPathComponent("Show (2).mkv").path))
        XCTAssertEqual(try Data(contentsOf: originals.appendingPathComponent("Show.mkv")), Data("old".utf8))
    }

    func testTrashSettingUsesTheInjectedTrasher() async throws {
        let root = try makeRoot()
        let original = try write(MatroskaFixture.file(cuesAtFront: false), name: "Show.mkv", in: root)
        let trashBin = root.appendingPathComponent("Trash", isDirectory: true)
        try FileManager.default.createDirectory(at: trashBin, withIntermediateDirectories: true)
        let script = ScriptMkclean(payload: MatroskaFixture.file(cuesAtFront: true))
        let events = await run([scanned(original)], originals: .trash, script: script, root: root, hasTrash: true, trashItem: { url in
            let parked = trashBin.appendingPathComponent(url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: parked)
            return parked
        })
        XCTAssertTrue(events.contains { event in
            if case let .log(line) = event { return line.strategy == ReplaceKind.trash.rawValue }
            return false
        })
        XCTAssertTrue(FileManager.default.fileExists(atPath: trashBin.appendingPathComponent("Show.mkv").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("Originals").path))
    }

    func testNoTrashFallsBackToOriginals() async throws {
        let root = try makeRoot()
        let original = try write(MatroskaFixture.file(cuesAtFront: false), name: "Show.mkv", in: root)
        let script = ScriptMkclean(payload: MatroskaFixture.file(cuesAtFront: true))
        let events = await run([scanned(original)], originals: .trash, script: script, root: root, hasTrash: false, trashItem: { _ in
            throw VolumeTrashError.noTrash
        })
        XCTAssertTrue(events.contains { event in
            if case let .log(line) = event { return line.strategy == ReplaceKind.trashFellBackToOriginals.rawValue }
            return false
        })
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("Originals/Show.mkv").path))
    }

    func testTrashThrowingNoTrashFallsBack() async throws {
        let root = try makeRoot()
        let original = try write(MatroskaFixture.file(cuesAtFront: false), name: "Show.mkv", in: root)
        let script = ScriptMkclean(payload: MatroskaFixture.file(cuesAtFront: true))
        let events = await run([scanned(original)], originals: .trash, script: script, root: root, hasTrash: true, trashItem: { _ in
            throw VolumeTrashError.noTrash
        })
        XCTAssertTrue(events.contains { event in
            if case let .finished(_, failed, _, movedToTrash, usedOriginals) = event {
                return failed == 0 && movedToTrash == false && usedOriginals
            }
            return false
        })
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("Originals/Show.mkv").path))
    }

    func testVerifyFailureDoesNotReplace() async throws {
        let root = try makeRoot()
        let bytes = MatroskaFixture.file(cuesAtFront: false)
        let original = try write(bytes, name: "Show.mkv", in: root)
        let script = ScriptMkclean(payload: bytes)
        let events = await run([scanned(original)], originals: .folder, script: script, root: root)
        XCTAssertEqual(try Data(contentsOf: original), bytes)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("Originals").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: OptimizeTemp.url(beside: original).path))
        XCTAssertTrue(events.contains { event in
            if case let .update(_, .failed(failure)) = event { return failure.tag == OptimizeFailureTag.verify }
            return false
        })
    }

    func testNonZeroExitLeavesTheOriginal() async throws {
        let root = try makeRoot()
        let bytes = MatroskaFixture.file(cuesAtFront: false)
        let original = try write(bytes, name: "Show.mkv", in: root)
        let script = ScriptMkclean(payload: bytes, status: 7)
        _ = await run([scanned(original)], originals: .folder, script: script, root: root)
        XCTAssertEqual(try Data(contentsOf: original), bytes)
        XCTAssertFalse(FileManager.default.fileExists(atPath: OptimizeTemp.url(beside: original).path))
    }

    func testLowSpaceDoesNotRunMkclean() async throws {
        let root = try makeRoot()
        let original = try write(MatroskaFixture.file(cuesAtFront: false), name: "Show.mkv", in: root)
        let script = ScriptMkclean(payload: MatroskaFixture.file(cuesAtFront: true))
        let events = await run([scanned(original, size: 5_000_000)], originals: .folder, script: script, root: root, freeBytes: 100)
        XCTAssertEqual(script.callCount, 0)
        XCTAssertTrue(events.contains { event in
            if case let .update(_, .failed(failure)) = event { return failure.tag == OptimizeFailureTag.diskFull }
            return false
        })
    }

    func testUnknownFreeSpaceStillRunsMkclean() async throws {
        let root = try makeRoot()
        let original = try write(MatroskaFixture.file(cuesAtFront: false), name: "Show.mkv", in: root)
        let script = ScriptMkclean(payload: MatroskaFixture.file(cuesAtFront: true))
        let events = await run(
            [scanned(original, size: 5_000_000)],
            originals: .folder,
            script: script,
            root: root,
            freeBytes: nil
        )
        XCTAssertEqual(script.callCount, 1)
        XCTAssertTrue(events.contains { event in
            if case let .finished(optimized, failed, _, _, _) = event { return optimized == 1 && failed == 0 }
            return false
        })
    }

    func testVanishedFileFailsAsShareDisconnected() async throws {
        let root = try makeRoot()
        let original = try write(MatroskaFixture.file(cuesAtFront: false), name: "Show.mkv", in: root)
        try FileManager.default.removeItem(at: original)
        let script = ScriptMkclean(payload: MatroskaFixture.file(cuesAtFront: true))
        let events = await run([scanned(original)], originals: .folder, script: script, root: root)
        XCTAssertEqual(script.callCount, 0)
        XCTAssertEqual(try? Data(contentsOf: original), nil)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("Originals").path))
        XCTAssertTrue(events.contains { event in
            if case let .update(_, .failed(failure)) = event { return failure.tag == OptimizeFailureTag.share }
            return false
        })
    }

    func testOneFileAtATime() async throws {
        let root = try makeRoot()
        let first = try write(MatroskaFixture.file(cuesAtFront: false), name: "A.mkv", in: root)
        let second = try write(MatroskaFixture.file(cuesAtFront: false), name: "B.mkv", in: root)
        let script = ScriptMkclean(payload: MatroskaFixture.file(cuesAtFront: true), delayNanoseconds: 40_000_000)
        _ = await run([scanned(first), scanned(second)], originals: .folder, script: script, root: root)
        XCTAssertEqual(script.maxInFlight, 1)
        XCTAssertEqual(script.callCount, 2)
    }

    func testImmediateStopSkipsTheRestAndDeletesTheTemp() async throws {
        let root = try makeRoot()
        let first = try write(MatroskaFixture.file(cuesAtFront: false), name: "A.mkv", in: root)
        let second = try write(MatroskaFixture.file(cuesAtFront: false), name: "B.mkv", in: root)
        let script = ScriptMkclean(payload: MatroskaFixture.file(cuesAtFront: true), pause: true)
        let runner = makeRunner(script: script)
        let files = [scanned(first), scanned(second)]
        let task = Task {
            await collect(runner.run(files: files, originals: .folder))
        }
        await waitUntil { script.callCount >= 1 }
        // Cancel the in-flight mkclean, not the collector, so the stopped event is still delivered.
        script.cancel()
        let events = await task.value
        XCTAssertEqual(script.callCount, 1)
        XCTAssertTrue(events.contains { event in
            if case .stopped = event { return true }
            return false
        })
        XCTAssertFalse(FileManager.default.fileExists(atPath: OptimizeTemp.url(beside: first).path))
        XCTAssertEqual(try Data(contentsOf: first), MatroskaFixture.file(cuesAtFront: false))
    }

    func testFinishFirstCompletesTheCurrentFileOnly() async throws {
        let root = try makeRoot()
        let first = try write(MatroskaFixture.file(cuesAtFront: false), name: "A.mkv", in: root)
        let second = try write(MatroskaFixture.file(cuesAtFront: false), name: "B.mkv", in: root)
        let script = ScriptMkclean(payload: MatroskaFixture.file(cuesAtFront: true), pause: true)
        let stop = OptimizeStop()
        let runner = makeRunner(script: script, stop: stop)
        let files = [scanned(first), scanned(second)]
        let task = Task {
            await collect(runner.run(files: files, originals: .folder))
        }
        await waitUntil { script.callCount >= 1 }
        stop.requestStop()
        script.release()
        let events = await task.value
        XCTAssertEqual(script.callCount, 1)
        XCTAssertTrue(events.contains { event in
            if case let .stopped(optimized, _) = event { return optimized == 1 }
            return false
        })
        XCTAssertEqual(CuesInspector().inspectQuiet(url: first).status, .front)
        XCTAssertEqual(try Data(contentsOf: second), MatroskaFixture.file(cuesAtFront: false))
    }

    func testReleaseBeforeThePausedRunStartsIsRemembered() async throws {
        let root = try makeRoot()
        let input = try write(MatroskaFixture.file(cuesAtFront: false), name: "A.mkv", in: root)
        let output = root.appendingPathComponent("A.optimized.mkv")
        let script = ScriptMkclean(payload: MatroskaFixture.file(cuesAtFront: true), pause: true)
        script.release()
        let result = try await script.run(input: input, output: output) { _ in }
        XCTAssertEqual(result.status, 0)
        XCTAssertEqual(script.callCount, 1)
        XCTAssertEqual(try Data(contentsOf: output), MatroskaFixture.file(cuesAtFront: true))
    }

    func testRealMkcleanWhenEnvironmentIsSet() async throws {
        guard let path = ProcessInfo.processInfo.environment["CUEFLUX_MKCLEAN"],
              FileManager.default.isExecutableFile(atPath: path) else {
            return
        }
        let root = try makeRoot()
        let original = try write(MatroskaFixture.file(cuesAtFront: false), name: "Show.mkv", in: root)
        let runner = OptimizeRunner(
            mkclean: ProcessMkcleanRunner(executable: path),
            environment: environment(freeBytes: Int64.max, hasTrash: false, trashItem: { _ in
                throw VolumeTrashError.noTrash
            })
        )
        let events = await collect(runner.run(files: [scanned(original)], originals: .folder))
        let optimized = events.contains { event in
            if case let .finished(count, failed, _, _, _) = event { return count == 1 && failed == 0 }
            return false
        }
        if optimized {
            XCTAssertEqual(CuesInspector().inspectQuiet(url: original).status, .front)
        }
    }

    func testSilentMkcleanBecomesTimedOutRowAndNextFileStillRuns() async throws {
        func writeSilentScript(in folder: URL) throws -> String {
            let url = folder.appendingPathComponent("mkclean-stub")
            try Data("#!/bin/sh\nsleep 30\n".utf8).write(to: url)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
            return url.path
        }

        let root = try makeRoot()
        let executable = try writeSilentScript(in: root)
        let bytes = MatroskaFixture.file(cuesAtFront: false)
        let one = try write(bytes, name: "One.mkv", in: root)
        let two = try write(bytes, name: "Two.mkv", in: root)
        let runner = OptimizeRunner(
            mkclean: ProcessMkcleanRunner(
                executable: executable,
                timeouts: MkcleanTimeouts(stall: 0.6, drain: 0.5)
            ),
            environment: environment(freeBytes: Int64.max, hasTrash: false, trashItem: { _ in
                throw VolumeTrashError.noTrash
            })
        )
        let started = Date()
        let events = await collect(runner.run(files: [scanned(one), scanned(two)], originals: .folder))
        XCTAssertLessThan(Date().timeIntervalSince(started), 8)

        let timedOut = events.compactMap { event -> String? in
            if case let .update(path, .failed(failure)) = event, failure.tag == "Timed out" {
                return path
            }
            return nil
        }
        XCTAssertEqual(Set(timedOut), [one.path, two.path])

        let finishedCount = events.filter { event in
            if case .finished = event { return true }
            return false
        }.count
        XCTAssertEqual(finishedCount, 1)
        guard case let .finished(optimized, failed, total, _, _) = events.last else {
            XCTFail("finished should be the last event")
            return
        }
        XCTAssertEqual(optimized, 0)
        XCTAssertEqual(failed, 2)
        XCTAssertEqual(total, 2)

        XCTAssertEqual(try Data(contentsOf: one), bytes)
        XCTAssertEqual(try Data(contentsOf: two), bytes)
        let names = try FileManager.default.contentsOfDirectory(atPath: root.path)
        XCTAssertFalse(names.contains { $0.contains(".cueflux-tmp.mkv") })
    }

    func testReplaceSwapsTheOriginalWithoutOriginalsOrTrash() async throws {
        let root = try makeRoot()
        let original = try write(MatroskaFixture.file(cuesAtFront: false), name: "Show.mkv", in: root)
        let front = MatroskaFixture.file(cuesAtFront: true)
        let script = ScriptMkclean(payload: front)
        let hits = HitCounter()
        let events = await run([scanned(original)], originals: .replace, script: script, root: root, hasTrash: true, trashItem: { url in
            hits.mark()
            throw VolumeTrashError.failed("trash should not run for \(url.lastPathComponent)")
        })
        XCTAssertEqual(hits.count, 0)
        XCTAssertEqual(try Data(contentsOf: original), front)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("Originals").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: OptimizeTemp.url(beside: original).path))
        XCTAssertTrue(events.contains { event in
            if case let .log(line) = event {
                return line.strategy == ReplaceKind.replaced.rawValue && line.result == "Optimized"
            }
            return false
        })
        XCTAssertTrue(events.contains { event in
            if case let .finished(optimized, failed, _, movedToTrash, usedOriginals) = event {
                return optimized == 1 && failed == 0 && movedToTrash == false && usedOriginals == false
            }
            return false
        })
    }

    func testReplaceSwapFailureLeavesTheOriginalAndDeletesTheTemp() async throws {
        let root = try makeRoot()
        let bytes = MatroskaFixture.file(cuesAtFront: false)
        let original = try write(bytes, name: "Show.mkv", in: root)
        let script = ScriptMkclean(payload: MatroskaFixture.file(cuesAtFront: true))
        let events = await run(
            [scanned(original)],
            originals: .replace,
            script: script,
            root: root,
            replaceItem: { _, _ in throw ReplaceFailure(reason: "disk locked") }
        )
        XCTAssertEqual(try Data(contentsOf: original), bytes)
        XCTAssertFalse(FileManager.default.fileExists(atPath: OptimizeTemp.url(beside: original).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("Originals").path))
        XCTAssertTrue(events.contains { event in
            if case let .update(_, .failed(failure)) = event {
                return failure.tag == "Couldn't replace"
                    && failure.detail == "The optimized copy couldn't be swapped in for the original: disk locked. The original wasn't changed and the copy was deleted."
            }
            return false
        })
    }

    func testReplaceVerifyFailureLeavesTheOriginal() async throws {
        let root = try makeRoot()
        let bytes = MatroskaFixture.file(cuesAtFront: false)
        let original = try write(bytes, name: "Show.mkv", in: root)
        let script = ScriptMkclean(payload: bytes)
        let hits = HitCounter()
        let events = await run([scanned(original)], originals: .replace, script: script, root: root, trashItem: { _ in
            hits.mark()
            throw VolumeTrashError.failed("trash should not run")
        })
        XCTAssertEqual(hits.count, 0)
        XCTAssertEqual(try Data(contentsOf: original), bytes)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("Originals").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: OptimizeTemp.url(beside: original).path))
        XCTAssertTrue(events.contains { event in
            if case let .update(_, .failed(failure)) = event { return failure.tag == OptimizeFailureTag.verify }
            return false
        })
    }

    func testNonASCIIFileNamesUseAnASCIIAliasAndKeepTheOriginalName() async throws {
        let names = [
            "Caf\u{00E9} \u{2013} \u{65E5}\u{672C}\u{8A9E} clip.mkv",
            "Buble\u{0301}.mkv",
            "Take\u{2013}Two.mkv"
        ]
        for name in names {
            let root = try makeRoot()
            let originalBytes = MatroskaFixture.file(cuesAtFront: false)
            let optimizedBytes = MatroskaFixture.file(cuesAtFront: true)
            let original = try write(originalBytes, name: name, in: root)
            XCTAssertTrue(CueFluxWorkFiles.needsInputAlias(original.lastPathComponent))
            let script = ScriptMkclean(payload: optimizedBytes)
            let events = await run([scanned(original)], originals: .folder, script: script, root: root)
            XCTAssertEqual(try Data(contentsOf: original), optimizedBytes)
            XCTAssertEqual(original.lastPathComponent, name)
            XCTAssertTrue(events.contains { event in
                if case let .finished(optimized, failed, _, _, _) = event { return optimized == 1 && failed == 0 }
                return false
            })
            let launch = try XCTUnwrap(script.arguments.first)
            let directory = try XCTUnwrap(script.workingDirectories.first)
            let input = try XCTUnwrap(script.inputs.first)
            assertRelativeASCII(launch)
            XCTAssertEqual(directory.standardizedFileURL.path, root.standardizedFileURL.path)
            XCTAssertTrue(CueFluxWorkFiles.isInputAliasName(launch[0]))
            XCTAssertTrue(CueFluxWorkFiles.isTempAliasName(launch[1]))
            XCTAssertEqual(input.lastPathComponent, launch[0])
            XCTAssertNotEqual(launch[0], original.lastPathComponent)
            XCTAssertEqual(script.inputWasPresent, [true])
            XCTAssertEqual(try XCTUnwrap(script.outputs.first).lastPathComponent, launch[1])
            try assertNoStaleWorkFiles(in: root)
            let kept = root.appendingPathComponent("Originals").appendingPathComponent(name)
            XCTAssertEqual(try Data(contentsOf: kept), originalBytes)
        }
    }

    func testNonASCIIParentWithASCIIFileNameDoesNotAlias() async throws {
        let root = try makeRoot()
        let parent = root.appendingPathComponent("映画", isDirectory: true)
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        let originalBytes = MatroskaFixture.file(cuesAtFront: false)
        let optimizedBytes = MatroskaFixture.file(cuesAtFront: true)
        let original = try write(originalBytes, name: "Show.mkv", in: parent)
        XCTAssertFalse(CueFluxWorkFiles.needsInputAlias(original.lastPathComponent))
        let script = ScriptMkclean(payload: optimizedBytes)
        let events = await run([scanned(original)], originals: .folder, script: script, root: root)
        XCTAssertEqual(try Data(contentsOf: original), optimizedBytes)
        XCTAssertTrue(events.contains { event in
            if case let .finished(optimized, failed, _, _, _) = event { return optimized == 1 && failed == 0 }
            return false
        })
        let launch = try XCTUnwrap(script.arguments.first)
        XCTAssertEqual(launch, ["Show.mkv", ".Show.mkv.cueflux-tmp.mkv"])
        assertRelativeASCII(launch)
        let directory = try XCTUnwrap(script.workingDirectories.first)
        XCTAssertEqual(directory.standardizedFileURL.path, parent.standardizedFileURL.path)
        XCTAssertEqual(try XCTUnwrap(script.inputs.first).lastPathComponent, "Show.mkv")
        try assertNoStaleWorkFiles(in: parent)
        XCTAssertFalse(FileManager.default.fileExists(atPath: OptimizeTemp.url(beside: original).path))
    }

    func testHardLinkFailureFallsBackToCopy() async throws {
        let root = try makeRoot()
        let name = "Caf\u{00E9}.mkv"
        let originalBytes = MatroskaFixture.file(cuesAtFront: false)
        let optimizedBytes = MatroskaFixture.file(cuesAtFront: true)
        let original = try write(originalBytes, name: name, in: root)
        let script = ScriptMkclean(payload: optimizedBytes)
        let copies = HitCounter()
        let events = await run(
            [scanned(original)],
            originals: .folder,
            script: script,
            root: root,
            linkItem: { _, _ in
                throw CocoaError(.fileWriteUnknown)
            },
            copyItem: { source, destination in
                copies.mark()
                try FileManager.default.copyItem(at: source, to: destination)
            }
        )
        XCTAssertEqual(copies.count, 1)
        XCTAssertEqual(script.callCount, 1)
        XCTAssertEqual(try Data(contentsOf: original), optimizedBytes)
        let launch = try XCTUnwrap(script.arguments.first)
        XCTAssertTrue(CueFluxWorkFiles.isInputAliasName(launch[0]))
        XCTAssertTrue(CueFluxWorkFiles.isTempAliasName(launch[1]))
        assertRelativeASCII(launch)
        XCTAssertEqual(
            try XCTUnwrap(script.workingDirectories.first).standardizedFileURL.path,
            root.standardizedFileURL.path
        )
        XCTAssertEqual(script.inputWasPresent, [true])
        XCTAssertTrue(events.contains { event in
            if case let .finished(optimized, failed, _, _, _) = event { return optimized == 1 && failed == 0 }
            return false
        })
        try assertNoStaleWorkFiles(in: root)
        XCTAssertEqual(original.lastPathComponent, name)
    }

    func testCopyFallbackStopsWhenFreeSpaceCannotHoldTheExtraCopy() async throws {
        let root = try makeRoot()
        let original = try write(MatroskaFixture.file(cuesAtFront: false), name: "Caf\u{00E9}.mkv", in: root)
        let script = ScriptMkclean(payload: MatroskaFixture.file(cuesAtFront: true))
        let copies = HitCounter()
        let size: Int64 = 5_000_000
        let events = await run(
            [scanned(original, size: size)],
            originals: .folder,
            script: script,
            root: root,
            freeBytes: OptimizeSpace.bytesNeeded(largestFile: size),
            linkItem: { _, _ in
                throw CocoaError(.fileWriteUnknown)
            },
            copyItem: { _, _ in
                copies.mark()
                throw CocoaError(.fileWriteOutOfSpace)
            }
        )
        XCTAssertEqual(script.callCount, 0)
        XCTAssertEqual(copies.count, 0)
        XCTAssertTrue(events.contains { event in
            if case let .update(_, .failed(failure)) = event { return failure.tag == OptimizeFailureTag.diskFull }
            return false
        })
        try assertNoStaleWorkFiles(in: root)
        XCTAssertEqual(try Data(contentsOf: original), MatroskaFixture.file(cuesAtFront: false))
    }

    func testAliasAndTempAreRemovedWhenMkcleanFails() async throws {
        let root = try makeRoot()
        let bytes = MatroskaFixture.file(cuesAtFront: false)
        let original = try write(bytes, name: "Caf\u{00E9}.mkv", in: root)
        let script = ScriptMkclean(payload: bytes, status: 7)
        _ = await run([scanned(original)], originals: .folder, script: script, root: root)
        XCTAssertEqual(script.callCount, 1)
        let launch = try XCTUnwrap(script.arguments.first)
        XCTAssertTrue(CueFluxWorkFiles.isInputAliasName(try XCTUnwrap(launch.first)))
        XCTAssertEqual(try Data(contentsOf: original), bytes)
        try assertNoStaleWorkFiles(in: root)
    }

    func testAliasAndTempAreRemovedWhenCancelled() async throws {
        let root = try makeRoot()
        let bytes = MatroskaFixture.file(cuesAtFront: false)
        let original = try write(bytes, name: "Caf\u{00E9} \u{2013} clip.mkv", in: root)
        let script = ScriptMkclean(payload: MatroskaFixture.file(cuesAtFront: true), pause: true)
        let runner = makeRunner(script: script)
        let files = [scanned(original)]
        let task = Task {
            await collect(runner.run(files: files, originals: .folder))
        }
        await waitUntil { script.callCount >= 1 }
        XCTAssertEqual(script.inputWasPresent, [true])
        XCTAssertTrue(CueFluxWorkFiles.isInputAliasName(try XCTUnwrap(script.inputs.first).lastPathComponent))
        script.cancel()
        let events = await task.value
        XCTAssertTrue(events.contains { event in
            if case .stopped = event { return true }
            return false
        })
        XCTAssertEqual(try Data(contentsOf: original), bytes)
        try assertNoStaleWorkFiles(in: root)
    }

    func testAliasAndTempAreRemovedWhenMkcleanStalls() async throws {
        let root = try makeRoot()
        let executable = root.appendingPathComponent("mkclean-stub")
        try Data("#!/bin/sh\nsleep 30\n".utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        let bytes = MatroskaFixture.file(cuesAtFront: false)
        let original = try write(bytes, name: "Caf\u{00E9}.mkv", in: root)
        let runner = OptimizeRunner(
            mkclean: ProcessMkcleanRunner(
                executable: executable.path,
                timeouts: MkcleanTimeouts(stall: 0.6, drain: 0.5)
            ),
            environment: environment(freeBytes: Int64.max, hasTrash: false)
        )
        let started = Date()
        let events = await collect(runner.run(files: [scanned(original)], originals: .folder))
        XCTAssertLessThan(Date().timeIntervalSince(started), 8)
        XCTAssertTrue(events.contains { event in
            if case let .update(_, .failed(failure)) = event { return failure.tag == "Timed out" }
            return false
        })
        XCTAssertEqual(try Data(contentsOf: original), bytes)
        try assertNoStaleWorkFiles(in: root)
    }

    func testASCIINameAndFolderUsesRelativeArgumentsWithoutAnAlias() async throws {
        let root = try makeRoot()
        let originalBytes = MatroskaFixture.file(cuesAtFront: false)
        let optimizedBytes = MatroskaFixture.file(cuesAtFront: true)
        let original = try write(originalBytes, name: "Show.mkv", in: root)
        let script = ScriptMkclean(payload: optimizedBytes)
        let events = await run([scanned(original)], originals: .replace, script: script, root: root)
        XCTAssertEqual(try Data(contentsOf: original), optimizedBytes)
        let launch = try XCTUnwrap(script.arguments.first)
        XCTAssertEqual(launch, ["Show.mkv", ".Show.mkv.cueflux-tmp.mkv"])
        assertRelativeASCII(launch)
        XCTAssertEqual(
            try XCTUnwrap(script.workingDirectories.first).standardizedFileURL.path,
            root.standardizedFileURL.path
        )
        XCTAssertEqual(try XCTUnwrap(script.inputs.first).lastPathComponent, "Show.mkv")
        XCTAssertFalse(FileManager.default.fileExists(atPath: OptimizeTemp.url(beside: original).path))
        try assertNoStaleWorkFiles(in: root)
        XCTAssertTrue(events.contains { event in
            if case let .finished(optimized, failed, _, _, _) = event { return optimized == 1 && failed == 0 }
            return false
        })
    }

    func testChosenFolderKeepsANonASCIINameFromTheTempURL() async throws {
        let root = try makeRoot()
        let movies = root.appendingPathComponent("Movies", isDirectory: true)
        try FileManager.default.createDirectory(at: movies, withIntermediateDirectories: true)
        let parked = root.appendingPathComponent("Parked", isDirectory: true)
        try FileManager.default.createDirectory(at: parked, withIntermediateDirectories: true)
        let name = "Caf\u{00E9}.mkv"
        let originalBytes = MatroskaFixture.file(cuesAtFront: false)
        let optimizedBytes = MatroskaFixture.file(cuesAtFront: true)
        let original = try write(originalBytes, name: name, in: movies)
        let script = ScriptMkclean(payload: optimizedBytes)
        let destination = ChosenFolderTarget(scannedRoot: movies, chosenFolder: parked, caseSensitive: true)
        _ = await run(
            [scanned(original)],
            originals: .chosenFolder,
            script: script,
            root: root,
            destination: destination
        )
        XCTAssertEqual(try Data(contentsOf: original), optimizedBytes)
        XCTAssertEqual(original.lastPathComponent, name)
        let parkedFile = parked.appendingPathComponent("Movies/\(name)")
        XCTAssertEqual(try Data(contentsOf: parkedFile), originalBytes)
        let launch = try XCTUnwrap(script.arguments.first)
        XCTAssertTrue(CueFluxWorkFiles.isTempAliasName(launch[1]))
        XCTAssertEqual(try XCTUnwrap(script.outputs.first).lastPathComponent, launch[1])
        try assertNoStaleWorkFiles(in: movies)
    }

    func testStaleAliasSweepRemovesOnlyMatchingWorkFiles() throws {
        let root = try makeRoot()
        let caseSensitive = try volumeIsCaseSensitive(root)
        let id = "A1B2C3D4-E5F6-7890-ABCD-EF1234567890"
        // Different digits, not only letter case, so this is a second file on case-insensitive APFS.
        let lowerID = "b1b2c3d4-e5f6-7890-abcd-ef1234567890"
        let alias = root.appendingPathComponent(".cueflux-\(id).in.mkv")
        let temp = root.appendingPathComponent(".cueflux-\(id).cueflux-tmp.mkv")
        let lower = root.appendingPathComponent(".cueflux-\(lowerID).in.mkv")
        let dotfile = root.appendingPathComponent(".hidden.mkv")
        let user = root.appendingPathComponent("Show.mkv")
        let almost = root.appendingPathComponent(".cueflux-not-a-uuid.in.mkv")
        let asciiTemp = root.appendingPathComponent(".Show.mkv.cueflux-tmp.mkv")
        // Same UUID plus an extra token. Survives, and does not collide with the alias on APFS.
        let nearMissName = ".cueflux-\(id)-copy.in.mkv"
        let nearMiss = root.appendingPathComponent(nearMissName)
        let directoryName = ".cueflux-\(id).cueflux-tmp.mkv.extra"
        let asDirectory = root.appendingPathComponent(".cueflux-BBBBBBBB-E5F6-7890-ABCD-EF1234567890.in.mkv", isDirectory: true)
        for url in [alias, temp, lower, dotfile, user, almost, asciiTemp, nearMiss] {
            try Data("x".utf8).write(to: url)
        }
        try Data("nope".utf8).write(to: root.appendingPathComponent(directoryName))
        try FileManager.default.createDirectory(at: asDirectory, withIntermediateDirectories: true)
        try Data("keep".utf8).write(to: asDirectory.appendingPathComponent("inside.txt"))
        var expectedRemoved: Set<String> = [
            ".cueflux-\(id).in.mkv",
            ".cueflux-\(id).cueflux-tmp.mkv",
            ".cueflux-\(lowerID).in.mkv"
        ]
        // Same UUID, other hex case. Only a case-sensitive volume can store this beside the uppercase alias.
        let caseTwin = ".cueflux-\(id.lowercased()).in.mkv"
        if caseSensitive {
            try Data("x".utf8).write(to: root.appendingPathComponent(caseTwin))
            expectedRemoved.insert(caseTwin)
        }
        let removed = Set(CueFluxWorkFiles.removeStale(in: root))
        XCTAssertEqual(removed, expectedRemoved)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dotfile.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: user.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: almost.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: asciiTemp.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: nearMiss.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent(directoryName).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: asDirectory.path))
        XCTAssertTrue(CueFluxWorkFiles.isStaleWorkFileName(".cueflux-\(id).in.mkv"))
        XCTAssertTrue(CueFluxWorkFiles.isStaleWorkFileName(caseTwin))
        XCTAssertTrue(CueFluxWorkFiles.isStaleWorkFileName(".cueflux-\(id.lowercased()).cueflux-tmp.mkv"))
        XCTAssertFalse(CueFluxWorkFiles.isStaleWorkFileName(".hidden.mkv"))
        XCTAssertFalse(CueFluxWorkFiles.isStaleWorkFileName("Show.mkv"))
        XCTAssertFalse(CueFluxWorkFiles.isStaleWorkFileName(".cueflux-not-a-uuid.in.mkv"))
        XCTAssertFalse(CueFluxWorkFiles.isStaleWorkFileName(".Show.mkv.cueflux-tmp.mkv"))
        XCTAssertFalse(CueFluxWorkFiles.isStaleWorkFileName(nearMissName))
        XCTAssertFalse(CueFluxWorkFiles.needsInputAlias("Show.mkv"))
        XCTAssertTrue(CueFluxWorkFiles.needsInputAlias("Caf\u{00E9}.mkv"))
        XCTAssertTrue(CueFluxWorkFiles.needsInputAlias("Buble\u{0301}.mkv"))
    }

    func testQuitCleanupRemovesTrackedAliasAndTempWithoutTouchingTheOriginal() throws {
        let root = try makeRoot()
        let original = try write(Data("original".utf8), name: "Caf\u{00E9}.mkv", in: root)
        let alias = root.appendingPathComponent(CueFluxWorkFiles.inputAliasName())
        let temp = root.appendingPathComponent(CueFluxWorkFiles.tempAliasName())
        try FileManager.default.linkItem(at: original, to: alias)
        try Data("temp".utf8).write(to: temp)
        let cleanup = OptimizeRunCleanup()
        cleanup.track(alias: alias, temp: temp)
        cleanup.removeTrackedFiles()
        XCTAssertFalse(FileManager.default.fileExists(atPath: alias.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: temp.path))
        XCTAssertEqual(try Data(contentsOf: original), Data("original".utf8))
        cleanup.removeTrackedFiles()
        XCTAssertEqual(try Data(contentsOf: original), Data("original".utf8))
    }

    private func assertRelativeASCII(
        _ arguments: [String],
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(arguments.count, 2, file: file, line: line)
        for argument in arguments {
            XCTAssertFalse(argument.contains("/"), argument, file: file, line: line)
            XCTAssertTrue(argument.unicodeScalars.allSatisfy(\.isASCII), argument, file: file, line: line)
        }
    }

    private func assertNoStaleWorkFiles(
        in folder: URL,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        for name in names {
            XCTAssertFalse(CueFluxWorkFiles.isStaleWorkFileName(name), name, file: file, line: line)
        }
    }

    private func run(
        _ files: [ScannedFile],
        originals: OriginalsMode,
        script: ScriptMkclean,
        root: URL,
        freeBytes: Int64? = Int64.max,
        hasTrash: Bool = false,
        replaceItem: (@Sendable (URL, URL) throws -> Void)? = nil,
        trashItem: (@Sendable (URL) throws -> URL)? = nil,
        linkItem: (@Sendable (URL, URL) throws -> Void)? = nil,
        copyItem: (@Sendable (URL, URL) throws -> Void)? = nil,
        destination: ChosenFolderTarget? = nil
    ) async -> [OptimizeEvent] {
        let runner = makeRunner(
            script: script,
            freeBytes: freeBytes,
            hasTrash: hasTrash,
            replaceItem: replaceItem,
            trashItem: trashItem,
            linkItem: linkItem,
            copyItem: copyItem
        )
        return await collect(runner.run(files: files, originals: originals, destination: destination))
    }

    private func makeRunner(
        script: ScriptMkclean,
        freeBytes: Int64? = Int64.max,
        hasTrash: Bool = false,
        stop: OptimizeStop = OptimizeStop(),
        replaceItem: (@Sendable (URL, URL) throws -> Void)? = nil,
        trashItem: (@Sendable (URL) throws -> URL)? = nil,
        linkItem: (@Sendable (URL, URL) throws -> Void)? = nil,
        copyItem: (@Sendable (URL, URL) throws -> Void)? = nil
    ) -> OptimizeRunner {
        OptimizeRunner(
            mkclean: script,
            environment: environment(
                freeBytes: freeBytes,
                hasTrash: hasTrash,
                replaceItem: replaceItem,
                trashItem: trashItem,
                linkItem: linkItem,
                copyItem: copyItem
            ),
            stop: stop
        )
    }

    private func environment(
        freeBytes: Int64?,
        hasTrash: Bool,
        replaceItem: (@Sendable (URL, URL) throws -> Void)? = nil,
        trashItem: (@Sendable (URL) throws -> URL)? = nil,
        linkItem: (@Sendable (URL, URL) throws -> Void)? = nil,
        copyItem: (@Sendable (URL, URL) throws -> Void)? = nil
    ) -> OptimizeEnvironment {
        let trash = trashItem ?? { _ in throw VolumeTrashError.noTrash }
        var environment = OptimizeEnvironment(
            freeBytes: { _ in freeBytes },
            hasTrash: { _ in hasTrash },
            trash: trash,
            volumeName: { _ in "PlexMedia" },
            now: { Date() }
        )
        if let replaceItem {
            environment.replaceItem = replaceItem
        }
        if let linkItem {
            environment.linkItem = linkItem
        }
        if let copyItem {
            environment.copyItem = copyItem
        }
        return environment
    }

    private func makeRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cueflux-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    /// APFS is case-insensitive by default, so two names that differ only by letter case are one file.
    private func volumeIsCaseSensitive(_ directory: URL) throws -> Bool {
        let token = "CaseProbe\(UUID().uuidString)"
        let lower = directory.appendingPathComponent(token.lowercased())
        let upper = directory.appendingPathComponent(token.uppercased())
        try Data("probe".utf8).write(to: lower)
        defer { try? FileManager.default.removeItem(at: lower) }
        guard !FileManager.default.fileExists(atPath: upper.path) else { return false }
        try Data("other".utf8).write(to: upper)
        defer { try? FileManager.default.removeItem(at: upper) }
        return try Data(contentsOf: lower) == Data("probe".utf8)
    }

    func testPassClockLogsCompletedPassesAndTheFileTotal() {
        let start = Date(timeIntervalSince1970: 1_000)
        let clock = OptimizePassClock(name: "Show.mkv", kind: .network, started: start)
        let partial = OptimizeProgress(pass: 1, passCount: 2, percent: 40, fraction: 0.2)
        XCTAssertEqual(clock.note(partial, now: start.addingTimeInterval(10)), [])
        let next = OptimizeProgress(pass: 2, passCount: 2, percent: 0, fraction: 0.5)
        XCTAssertEqual(
            clock.note(next, now: start.addingTimeInterval(30)),
            ["Optimize pass 1 of 2 Show.mkv network 30.0s"]
        )
        let done = OptimizeProgress(pass: 2, passCount: 2, percent: 100, fraction: 1)
        XCTAssertEqual(
            clock.note(done, now: start.addingTimeInterval(44)),
            ["Optimize pass 2 of 2 Show.mkv network 14.0s"]
        )
        XCTAssertEqual(clock.fileLine(at: start.addingTimeInterval(44)), "Optimize file Show.mkv network 44.0s")
        XCTAssertEqual(clock.note(done, now: start.addingTimeInterval(45)), [])
    }

    func testChosenFolderKeepsTheScannedLayoutOnTheSameVolume() async throws {
        let root = try makeRoot()
        let movies = root.appendingPathComponent("Movies", isDirectory: true)
        let season = movies.appendingPathComponent("Season1", isDirectory: true)
        try FileManager.default.createDirectory(at: season, withIntermediateDirectories: true)
        let parked = root.appendingPathComponent("Parked", isDirectory: true)
        try FileManager.default.createDirectory(at: parked, withIntermediateDirectories: true)
        let originalBytes = MatroskaFixture.file(cuesAtFront: false)
        let optimizedBytes = MatroskaFixture.file(cuesAtFront: true)
        let original = try write(originalBytes, name: "Show.mkv", in: season)
        let script = ScriptMkclean(payload: optimizedBytes)
        let destination = ChosenFolderTarget(scannedRoot: movies, chosenFolder: parked, caseSensitive: true)
        let events = await run(
            [scanned(original)],
            originals: .chosenFolder,
            script: script,
            root: root,
            destination: destination
        )
        let parkedFile = parked.appendingPathComponent("Movies/Season1/Show.mkv")
        XCTAssertEqual(try Data(contentsOf: parkedFile), originalBytes)
        XCTAssertEqual(try Data(contentsOf: original), optimizedBytes)
        XCTAssertEqual(script.callCount, 1)
        XCTAssertTrue(events.contains { event in
            if case let .finished(optimized, failed, _, _, usedOriginals) = event {
                return optimized == 1 && failed == 0 && usedOriginals
            }
            return false
        })
    }

    /// The chosen folder is on another volume with too little space: fails with disk full before mkclean runs.
    /// Needs a second volume. Uses /dev/shm when it exists and is a different volume; otherwise it skips.
    func testChosenFolderOnAnotherVolumeWithoutSpaceFailsDiskFullBeforeMkclean() async throws {
        let shm = URL(fileURLWithPath: "/dev/shm", isDirectory: true)
        var isDirectory = ObjCBool(false)
        try XCTSkipUnless(
            FileManager.default.fileExists(atPath: shm.path, isDirectory: &isDirectory) && isDirectory.boolValue,
            "No second volume is available here: /dev/shm does not exist, so cross-volume disk-full cannot be exercised."
        )
        let root = try makeRoot()
        let movies = root.appendingPathComponent("Movies", isDirectory: true)
        try FileManager.default.createDirectory(at: movies, withIntermediateDirectories: true)
        let original = try write(MatroskaFixture.file(cuesAtFront: false), name: "Show.mkv", in: movies)
        let other = shm.appendingPathComponent("cueflux-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: other) }
        try XCTSkipIf(
            ChosenFolderMove.sameVolume(original, other),
            "/dev/shm is on the same volume as the temporary folder, so cross-volume disk-full cannot be exercised."
        )
        let script = ScriptMkclean(payload: MatroskaFixture.file(cuesAtFront: true))
        let destination = ChosenFolderTarget(scannedRoot: movies, chosenFolder: other, caseSensitive: true)
        let events = await run(
            [scanned(original, size: 5_000_000)],
            originals: .chosenFolder,
            script: script,
            root: root,
            freeBytes: 100,
            destination: destination
        )
        XCTAssertEqual(script.callCount, 0)
        XCTAssertTrue(events.contains { event in
            if case let .update(_, .failed(failure)) = event { return failure.tag == OptimizeFailureTag.diskFull }
            return false
        })
    }

    func testChosenFolderMissingFailsBeforeMkclean() async throws {
        let root = try makeRoot()
        let movies = root.appendingPathComponent("Movies", isDirectory: true)
        try FileManager.default.createDirectory(at: movies, withIntermediateDirectories: true)
        let originalBytes = MatroskaFixture.file(cuesAtFront: false)
        let original = try write(originalBytes, name: "Show.mkv", in: movies)
        let missing = root.appendingPathComponent("MissingParked", isDirectory: true)
        let script = ScriptMkclean(payload: MatroskaFixture.file(cuesAtFront: true))
        let destination = ChosenFolderTarget(scannedRoot: movies, chosenFolder: missing, caseSensitive: true)
        let events = await run(
            [scanned(original)],
            originals: .chosenFolder,
            script: script,
            root: root,
            destination: destination
        )
        XCTAssertEqual(try Data(contentsOf: original), originalBytes)
        XCTAssertEqual(script.callCount, 0)
        let expected = OptimizeFailure.anotherFolderUnavailable(
            displayName: ChosenFolderMove.displayName(of: missing)
        )
        let failure = try XCTUnwrap(failedUpdate(events))
        XCTAssertEqual(failure.tag, "Couldn't replace")
        XCTAssertEqual(failure.detail, expected.detail)
    }

    func testChosenFolderWithoutADestinationFailsBeforeMkclean() async throws {
        let root = try makeRoot()
        let originalBytes = MatroskaFixture.file(cuesAtFront: false)
        let original = try write(originalBytes, name: "Show.mkv", in: root)
        let script = ScriptMkclean(payload: MatroskaFixture.file(cuesAtFront: true))
        let events = await run([scanned(original)], originals: .chosenFolder, script: script, root: root)
        XCTAssertEqual(try Data(contentsOf: original), originalBytes)
        XCTAssertEqual(script.callCount, 0)
        let expected = OptimizeFailure.anotherFolderMoveFailed(
            displayName: "another folder",
            reason: "No folder is chosen for originals."
        )
        let failure = try XCTUnwrap(failedUpdate(events))
        XCTAssertEqual(failure.tag, "Couldn't replace")
        XCTAssertEqual(failure.detail, expected.detail)
    }

    func testChosenFolderRejectsAFileOutsideTheScannedRoot() async throws {
        let root = try makeRoot()
        let movies = root.appendingPathComponent("Movies", isDirectory: true)
        let other = root.appendingPathComponent("Other", isDirectory: true)
        try FileManager.default.createDirectory(at: movies, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        let parked = root.appendingPathComponent("Parked", isDirectory: true)
        try FileManager.default.createDirectory(at: parked, withIntermediateDirectories: true)
        let originalBytes = MatroskaFixture.file(cuesAtFront: false)
        let original = try write(originalBytes, name: "Show.mkv", in: other)
        let script = ScriptMkclean(payload: MatroskaFixture.file(cuesAtFront: true))
        let destination = ChosenFolderTarget(scannedRoot: movies, chosenFolder: parked, caseSensitive: true)
        let events = await run(
            [scanned(original)],
            originals: .chosenFolder,
            script: script,
            root: root,
            destination: destination
        )
        XCTAssertEqual(try Data(contentsOf: original), originalBytes)
        XCTAssertEqual(script.callCount, 0)
        let expected = OptimizeFailure.anotherFolderMoveFailed(
            displayName: ChosenFolderMove.displayName(of: parked),
            reason: "The file is not inside the scanned folder."
        )
        let failure = try XCTUnwrap(failedUpdate(events))
        XCTAssertEqual(failure.tag, "Couldn't replace")
        XCTAssertEqual(failure.detail, expected.detail)
    }

    private func failedUpdate(_ events: [OptimizeEvent]) -> OptimizeFailure? {
        for event in events {
            if case let .update(_, .failed(failure)) = event { return failure }
        }
        return nil
    }

    private func write(_ data: Data, name: String, in folder: URL) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    private func scanned(_ url: URL, size: Int64? = nil) -> ScannedFile {
        let bytes = size ?? Int64((try? Data(contentsOf: url).count) ?? 0)
        return ScannedFile(url: url, name: url.lastPathComponent, relativeFolder: "Movies", size: bytes, status: .end)
    }

    private func waitUntil(timeoutNanoseconds: UInt64 = 2_000_000_000, _ body: () -> Bool) async {
        let start = DispatchTime.now().uptimeNanoseconds
        while !body() {
            if DispatchTime.now().uptimeNanoseconds - start > timeoutNanoseconds { return }
            await Task.yield()
        }
    }
}

/// File-level so a `Task` can collect events without capturing the test case.
private func collect(_ stream: AsyncStream<OptimizeEvent>) async -> [OptimizeEvent] {
    var events: [OptimizeEvent] = []
    for await event in stream {
        events.append(event)
    }
    return events
}

private final class HitCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var hits = 0

    func mark() {
        lock.lock()
        hits += 1
        lock.unlock()
    }

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return hits
    }
}

private final class ScriptMkclean: MkcleanRunning, @unchecked Sendable {
    let payload: Data
    let status: Int32
    let delayNanoseconds: UInt64
    let pause: Bool
    private let lock = NSLock()
    private var storedArguments: [[String]] = []
    private var storedOutputs: [URL] = []
    private var storedDirectories: [URL] = []
    private var storedInputs: [URL] = []
    private var storedInputPresent: [Bool] = []
    private var calls = 0
    private var inFlight = 0
    private var maxFlight = 0
    private var waiters: [CheckedContinuation<Void, Error>] = []
    private var cancelRequested = false
    private var releaseRequested = false

    init(payload: Data, status: Int32 = 0, delayNanoseconds: UInt64 = 0, pause: Bool = false) {
        self.payload = payload
        self.status = status
        self.delayNanoseconds = delayNanoseconds
        self.pause = pause
    }

    var arguments: [[String]] {
        lock.lock()
        defer { lock.unlock() }
        return storedArguments
    }

    var outputs: [URL] {
        lock.lock()
        defer { lock.unlock() }
        return storedOutputs
    }

    var workingDirectories: [URL] {
        lock.lock()
        defer { lock.unlock() }
        return storedDirectories
    }

    var inputs: [URL] {
        lock.lock()
        defer { lock.unlock() }
        return storedInputs
    }

    var inputWasPresent: [Bool] {
        lock.lock()
        defer { lock.unlock() }
        return storedInputPresent
    }

    var callCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return calls
    }

    var maxInFlight: Int {
        lock.lock()
        defer { lock.unlock() }
        return maxFlight
    }

    /// Resumes a paused run, including a release that wins the race before the waiter is queued.
    func release() {
        lock.lock()
        releaseRequested = true
        let pending = waiters
        waiters = []
        lock.unlock()
        for waiter in pending {
            waiter.resume()
        }
    }

    /// Resumes a paused run with `CancellationError`, including a cancel that wins the race before the waiter is queued.
    func cancel() {
        lock.lock()
        cancelRequested = true
        let pending = waiters
        waiters = []
        lock.unlock()
        for waiter in pending {
            waiter.resume(throwing: CancellationError())
        }
    }

    /// NSLock is unavailable in an async function under Swift 6. These helpers stay synchronous.
    private func beginRun(arguments: [String], output: URL, directory: URL, input: URL, inputPresent: Bool) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        calls += 1
        inFlight += 1
        maxFlight = max(maxFlight, inFlight)
        storedArguments.append(arguments)
        storedOutputs.append(output)
        storedDirectories.append(directory)
        storedInputs.append(input)
        storedInputPresent.append(inputPresent)
        return pause
    }

    private func enqueue(_ continuation: CheckedContinuation<Void, Error>) {
        lock.lock()
        let alreadyCancelled = cancelRequested
        let alreadyReleased = releaseRequested
        if !alreadyCancelled && !alreadyReleased {
            waiters.append(continuation)
        }
        lock.unlock()
        if alreadyCancelled {
            continuation.resume(throwing: CancellationError())
        } else if alreadyReleased {
            continuation.resume()
        }
    }

    private func endRun() {
        lock.lock()
        defer { lock.unlock() }
        inFlight -= 1
    }

    func run(
        input: URL,
        output: URL,
        onProgress: @escaping @Sendable (OptimizeProgress) -> Void
    ) async throws -> MkcleanRunResult {
        let launch = MkcleanInvocation.launch(input: input, output: output)
        let arguments = launch.arguments
        let present = FileManager.default.fileExists(atPath: input.path)
        let shouldPause = beginRun(
            arguments: arguments,
            output: output,
            directory: launch.workingDirectory,
            input: input,
            inputPresent: present
        )
        onProgress(OptimizeProgress(pass: 1, passCount: 1, percent: 41, fraction: 0.41))
        if shouldPause {
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                    enqueue(continuation)
                }
            } onCancel: {
                self.cancel()
            }
        }
        try Task.checkCancellation()
        if delayNanoseconds > 0 {
            try await Task.sleep(nanoseconds: delayNanoseconds)
        }
        try Task.checkCancellation()
        if status == 0 {
            try payload.write(to: output)
        }
        endRun()
        return MkcleanRunResult(status: status, arguments: arguments)
    }
}
