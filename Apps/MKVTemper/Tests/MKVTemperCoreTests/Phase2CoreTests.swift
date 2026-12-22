import Foundation
import XCTest
@testable import MKVTemperCore

final class Phase2CoreTests: XCTestCase {
    func testBareMkcleanPlanHasNoModeFlags() {
        let plan = RepairPlan.plan(
            for: .mkclean,
            inputName: "movie.mkv",
            intermediateName: ".mkvtemper-1.merge.mkv",
            outputName: ".mkvtemper-1.tmp.mkv"
        )
        XCTAssertEqual(plan.route, .mkclean)
        XCTAssertEqual(plan.steps.count, 1)
        XCTAssertEqual(plan.steps[0].tool, .mkclean)
        XCTAssertEqual(plan.steps[0].label, "mkclean")
        XCTAssertEqual(plan.steps[0].arguments, ["movie.mkv", ".mkvtemper-1.tmp.mkv"])
        assertNoRepairModeFlags(plan)
    }

    func testWRN0C0PlansMkvmergeThenBareMkclean() throws {
        let catalog = try DiagnosticCatalog.load()
        let advice = RepairAdvisor.advise(
            result: makeResult(
                diagnostics: [
                    MKValidatorDiagnostic(
                        code: "WRN0C0",
                        message: "Cues are not at the front",
                        severity: .warning
                    )
                ],
                cuesAtFront: false,
                warningCount: 1
            ),
            catalog: catalog
        )
        XCTAssertEqual(advice.route, .mkvmergeThenMkclean)

        let plan = RepairPlan.plan(
            for: advice.route,
            inputName: ".mkvtemper-1.in.mkv",
            intermediateName: ".mkvtemper-1.merge.mkv",
            outputName: ".mkvtemper-1.tmp.mkv"
        )
        XCTAssertEqual(plan.steps.map(\.tool), [.mkvmerge, .mkclean])
        XCTAssertEqual(plan.steps[0].label, "mkvmerge")
        XCTAssertEqual(
            plan.steps[0].arguments,
            ["-o", ".mkvtemper-1.merge.mkv", ".mkvtemper-1.in.mkv"]
        )
        XCTAssertEqual(plan.steps[1].label, "mkclean")
        XCTAssertEqual(
            plan.steps[1].arguments,
            [".mkvtemper-1.merge.mkv", ".mkvtemper-1.tmp.mkv"]
        )
        assertNoRepairModeFlags(plan)
    }

    func testManualAndIgnoreProduceNoSteps() {
        for route in [RepairRoute.manual, .ignore] {
            let plan = RepairPlan.plan(
                for: route,
                inputName: "a.mkv",
                intermediateName: "b.mkv",
                outputName: "c.mkv"
            )
            XCTAssertEqual(plan.route, route)
            XCTAssertTrue(plan.steps.isEmpty)
        }
    }

    func testShouldEscalateOnlyFailedBareMkclean() {
        let clean = makeResult()
        XCTAssertFalse(RepairPlan.shouldEscalate(from: .mkclean, mkcleanExitCode: 0, verifyResult: clean))
        XCTAssertTrue(RepairPlan.shouldEscalate(from: .mkclean, mkcleanExitCode: 1, verifyResult: clean))
        XCTAssertTrue(
            RepairPlan.shouldEscalate(
                from: .mkclean,
                mkcleanExitCode: 0,
                verifyResult: makeResult(
                    diagnostics: [
                        MKValidatorDiagnostic(code: "ERR005", message: "bad", severity: .error)
                    ]
                )
            )
        )
        XCTAssertTrue(
            RepairPlan.shouldEscalate(
                from: .mkclean,
                mkcleanExitCode: 0,
                verifyResult: makeResult(couldNotOpen: true, errorCount: 0)
            )
        )
        XCTAssertTrue(RepairPlan.shouldEscalate(from: .mkclean, mkcleanExitCode: 0, verifyResult: nil))
        XCTAssertFalse(
            RepairPlan.shouldEscalate(
                from: .mkclean,
                mkcleanExitCode: 0,
                verifyResult: makeResult(
                    diagnostics: [
                        MKValidatorDiagnostic(code: "WRN801", message: "warn", severity: .warning)
                    ],
                    warningCount: 1
                )
            )
        )
        XCTAssertFalse(
            RepairPlan.shouldEscalate(from: .mkvmergeThenMkclean, mkcleanExitCode: 7, verifyResult: nil)
        )
        XCTAssertFalse(RepairPlan.shouldEscalate(from: .manual, mkcleanExitCode: 1, verifyResult: nil))
        XCTAssertFalse(
            RepairPlan.shouldEscalate(
                from: .ignore,
                mkcleanExitCode: 9,
                verifyResult: makeResult(errorCount: 3)
            )
        )
    }

    func testFixAcceptanceCommitsCleanFileDespiteWarningExit() {
        let decision = FixAcceptance.evaluate(
            verifyResult: makeResult(
                exitCode: 1,
                diagnostics: [
                    MKValidatorDiagnostic(code: "WRN801", message: "warn", severity: .warning)
                ],
                cuesAtFront: true,
                warningCount: 1
            ),
            exitCode: 1
        )
        XCTAssertEqual(decision, .commit)
    }

    func testFixAcceptanceUnresolvedReasons() {
        let cues = FixAcceptance.evaluate(
            verifyResult: makeResult(
                diagnostics: [
                    MKValidatorDiagnostic(code: "WRN0C0", message: "cues", severity: .warning)
                ],
                cuesAtFront: false,
                warningCount: 1
            ),
            exitCode: 0
        )
        XCTAssertEqual(
            cues,
            .unresolved(
                remainingErrorCodes: [],
                remainingWarningCodes: ["WRN0C0"],
                reason: "Cues not at front"
            )
        )

        let errors = FixAcceptance.evaluate(
            verifyResult: makeResult(
                diagnostics: [
                    MKValidatorDiagnostic(code: "ERR010", message: "later", severity: .error),
                    MKValidatorDiagnostic(code: "ERR005", message: "earlier code", severity: .error),
                    MKValidatorDiagnostic(code: "ERR010", message: "dup", severity: .error),
                    MKValidatorDiagnostic(code: "WRN801", message: "warn", severity: .warning),
                ],
                cuesAtFront: false
            ),
            exitCode: 2
        )
        XCTAssertEqual(
            errors,
            .unresolved(
                remainingErrorCodes: ["ERR010", "ERR005"],
                remainingWarningCodes: ["WRN801"],
                reason: "ERR010 Persist"
            )
        )

        let closed = FixAcceptance.evaluate(
            verifyResult: makeResult(cuesAtFront: true, couldNotOpen: true, errorCount: 0),
            exitCode: -2
        )
        XCTAssertEqual(
            closed,
            .unresolved(remainingErrorCodes: [], remainingWarningCodes: [], reason: "Could not open file")
        )
    }

    func testOutputFolderKeepsNestedRelativePathAndExactFilename() throws {
        let destination = try OutputLayout.resolve(
            sourcePath: "/library/Season 01/映画.mkv",
            mode: .outputFolder(rootPath: "/Volumes/Out/"),
            scanRoots: ["/library/"]
        )
        XCTAssertEqual(destination.outputPath, "/Volumes/Out/Season 01/映画.mkv")
        XCTAssertEqual(destination.workDirectoryPath, "/Volumes/Out/Season 01")
        XCTAssertEqual(destination.finalFilename, "映画.mkv")

        let longest = try OutputLayout.resolve(
            sourcePath: "/vault/a/nested/film.mkv",
            mode: .outputFolder(rootPath: "/out"),
            scanRoots: ["/vault/a", "/vault/a/nested", "/other"]
        )
        XCTAssertEqual(longest.outputPath, "/out/film.mkv")
        XCTAssertEqual(longest.workDirectoryPath, "/out")
        XCTAssertEqual(longest.finalFilename, "film.mkv")
    }

    func testSaveNextToOriginalAndRefuseInPlace() throws {
        let destination = try OutputLayout.resolve(
            sourcePath: "/library/Season 01/Episode 02.mkv",
            mode: .saveNextToOriginal,
            scanRoots: ["/library"]
        )
        XCTAssertEqual(destination.outputPath, "/library/Season 01/Episode 02.repaired.mkv")
        XCTAssertEqual(destination.workDirectoryPath, "/library/Season 01")
        XCTAssertEqual(destination.finalFilename, "Episode 02.repaired.mkv")

        XCTAssertThrowsError(
            try OutputLayout.resolve(
                sourcePath: "/library/movie.mkv",
                mode: .outputFolder(rootPath: "/library"),
                scanRoots: ["/library"]
            )
        ) { error in
            XCTAssertEqual(error as? OutputLayoutError, .destinationEqualsSource)
        }

        XCTAssertThrowsError(
            try OutputLayout.resolve(
                sourcePath: "/library/./movie.mkv",
                mode: .outputFolder(rootPath: "/library/../library"),
                scanRoots: ["/library"]
            )
        ) { error in
            XCTAssertEqual(error as? OutputLayoutError, .destinationEqualsSource)
        }

        XCTAssertThrowsError(
            try OutputLayout.resolve(
                sourcePath: "/library/movie.mkv",
                mode: .outputFolder(rootPath: "  "),
                scanRoots: ["/library"]
            )
        ) { error in
            XCTAssertEqual(error as? OutputLayoutError, .missingOutputFolder)
        }
    }

    func testOutputCollision() throws {
        let path = "/out/Season 01/映画.mkv"
        XCTAssertThrowsError(
            try OutputLayout.checkCollision(destinationPath: path, fileExists: { $0 == path })
        ) { error in
            XCTAssertEqual(error as? OutputLayoutError, .outputAlreadyExists(path: path))
        }
        XCTAssertNoThrow(
            try OutputLayout.checkCollision(destinationPath: path, fileExists: { _ in false })
        )
    }

    func testRepairWorkFilesAliasStaleSweepAndValidatorArguments() {
        XCTAssertEqual(RepairWorkFiles.prefix, ".mkvtemper-")
        XCTAssertFalse(RepairWorkFiles.needsAlias(forFilename: "movie.mkv"))
        XCTAssertFalse(RepairWorkFiles.needsAlias(forPath: "/library/Season 01/movie.mkv"))
        XCTAssertTrue(RepairWorkFiles.needsAlias(forFilename: "映画.mkv"))
        XCTAssertTrue(RepairWorkFiles.needsAlias(forFilename: "café.mkv"))
        XCTAssertTrue(RepairWorkFiles.needsAlias(forPath: "/library/映画/movie.mkv"))
        XCTAssertFalse(RepairWorkFiles.needsAlias(forPath: ""))

        let set = RepairWorkFiles.WorkSet(id: "abc")
        XCTAssertEqual(set.id, "abc")
        XCTAssertEqual(set.inputAliasName, ".mkvtemper-abc.in.mkv")
        XCTAssertEqual(set.intermediateName, ".mkvtemper-abc.merge.mkv")
        XCTAssertEqual(set.tempOutputName, ".mkvtemper-abc.tmp.mkv")

        let filenames = [
            "movie.mkv",
            "neighbor.mkv",
            ".mkvtemper-abc.in.mkv",
            ".mkvtemper-abc.merge.mkv",
            ".mkvtemper-abc.tmp.mkv",
            ".mkvtemper-notes.txt",
            "README.md",
            "not-.mkvtemper-x.mkv",
        ]
        XCTAssertEqual(
            RepairWorkFiles.staleWorkFiles(in: filenames),
            [
                ".mkvtemper-abc.in.mkv",
                ".mkvtemper-abc.merge.mkv",
                ".mkvtemper-abc.tmp.mkv",
            ]
        )
        XCTAssertFalse(RepairWorkFiles.isOwnedWorkFile("neighbor.mkv"))
        XCTAssertTrue(RepairWorkFiles.isOwnedWorkFile(".mkvtemper-abc.tmp.mkv"))
        XCTAssertEqual(
            RepairWorkFiles.validatorArguments(forFilename: ".mkvtemper-abc.tmp.mkv"),
            ["--details", ".mkvtemper-abc.tmp.mkv"]
        )
    }

    func testVolumeFreeSpaceChooseAndEvaluate() {
        XCTAssertEqual(VolumeFreeSpace.choose(important: 10, available: 30, statfs: 5), 30)
        XCTAssertEqual(VolumeFreeSpace.choose(important: 40, available: 30, statfs: 100), 40)
        XCTAssertEqual(VolumeFreeSpace.choose(important: nil, available: 12, statfs: 99), 12)
        XCTAssertEqual(VolumeFreeSpace.choose(important: 7, available: nil, statfs: nil), 7)
        XCTAssertEqual(VolumeFreeSpace.choose(important: nil, available: nil, statfs: 3), 3)
        XCTAssertNil(VolumeFreeSpace.choose(important: nil, available: nil, statfs: nil))

        XCTAssertEqual(VolumeFreeSpace.evaluate(requiredBytes: 100, availableBytes: nil), .warnProceed)
        XCTAssertEqual(
            VolumeFreeSpace.evaluate(requiredBytes: 100, availableBytes: 99),
            .blockShortfall(requiredBytes: 100, availableBytes: 99)
        )
        XCTAssertEqual(VolumeFreeSpace.evaluate(requiredBytes: 100, availableBytes: 100), .proceed)
        XCTAssertEqual(VolumeFreeSpace.evaluate(requiredBytes: 100, availableBytes: 150), .proceed)
    }

    func testFixStatusLabelsSelectabilityAndVerificationText() throws {
        let titles: [(FixRowStatus, String)] = [
            (.ready, "Ready"),
            (.stale, "Stale"),
            (.missing, "Missing"),
            (.repairing, "Repairing"),
            (.revalidating, "Revalidating"),
            (.repaired, "Repaired"),
            (.unresolved, "Unresolved"),
            (.cancelled, "Cancelled"),
            (.failed, "Failed"),
        ]
        for (status, title) in titles {
            XCTAssertEqual(status.displayTitle, title)
            XCTAssertEqual(status.rawValue, String(describing: status))
        }

        XCTAssertFalse(FixRowStatus.missing.isSelectableForFix)
        XCTAssertFalse(FixRowStatus.stale.isSelectableForFix)
        XCTAssertTrue(FixRowStatus.ready.isSelectableForFix)
        XCTAssertTrue(FixRowStatus.repairing.isSelectableForFix)
        XCTAssertTrue(FixRowStatus.revalidating.isSelectableForFix)
        XCTAssertTrue(FixRowStatus.repaired.isSelectableForFix)
        XCTAssertTrue(FixRowStatus.unresolved.isSelectableForFix)
        XCTAssertTrue(FixRowStatus.cancelled.isSelectableForFix)
        XCTAssertTrue(FixRowStatus.failed.isSelectableForFix)

        XCTAssertEqual(FixRowStatus.repaired.verificationText(), "0 ERR · Web-Opt")
        XCTAssertEqual(
            FixRowStatus.repairing.verificationText(step: 2, total: 3, percent: 40),
            "Step 2/3 · 40%"
        )
        XCTAssertEqual(
            FixRowStatus.revalidating.verificationText(step: 1, total: 2, percent: 90),
            "Step 1/2 · 90%"
        )
        XCTAssertEqual(
            FixRowStatus.unresolved.verificationText(firstErrorCode: "ERR005"),
            "ERR005 Persist"
        )
        XCTAssertEqual(FixRowStatus.unresolved.verificationText(), "Unresolved")
        XCTAssertEqual(FixRowStatus.stale.verificationText(), "Modified on disk")
        XCTAssertEqual(FixRowStatus.missing.verificationText(), "Not on disk")
        XCTAssertEqual(FixRowStatus.ready.verificationText(), "Pending")
        XCTAssertEqual(FixRowStatus.cancelled.verificationText(), "Cancelled")
        XCTAssertEqual(
            FixRowStatus.failed.verificationText(failureReason: "Output already exists"),
            "Output already exists"
        )

        let data = try JSONEncoder().encode(FixRowStatus.repaired)
        XCTAssertEqual(try JSONDecoder().decode(FixRowStatus.self, from: data), .repaired)
    }

    private func assertNoRepairModeFlags(_ plan: RepairPlan) {
        let forbidden = ["--remux", "--optimize", "--optimize_nv"]
        for step in plan.steps {
            for argument in step.arguments {
                XCTAssertFalse(forbidden.contains(argument), argument)
            }
        }
    }

    private func makeResult(
        exitCode: Int32 = 0,
        diagnostics: [MKValidatorDiagnostic] = [],
        cuesAtFront: Bool = true,
        couldNotOpen: Bool = false,
        errorCount: Int? = nil,
        warningCount: Int? = nil
    ) -> MKValidatorResult {
        let errors = errorCount ?? diagnostics.filter { $0.severity == .error }.count
        let warnings = warningCount ?? diagnostics.filter { $0.severity == .warning }.count
        return MKValidatorResult(
            exitCode: exitCode,
            diagnostics: diagnostics,
            tracks: [],
            creator: nil,
            filePath: nil,
            appearsValid: !couldNotOpen && errors == 0,
            isWebOptimized: cuesAtFront,
            cuesAtFront: cuesAtFront,
            errorCount: errors,
            warningCount: warnings,
            couldNotOpen: couldNotOpen
        )
    }
}
