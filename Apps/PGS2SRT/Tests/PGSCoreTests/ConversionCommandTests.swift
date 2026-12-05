import XCTest
import PGSCore

final class ConversionCommandTests: XCTestCase {
    func testInputOnlyWritesSrtBesideTheSup() throws {
        let parsed = try ConversionCommand.parse(["pgs2srt", "Films/Movie.SUP"])
        guard case let .convert(command) = parsed else {
            return XCTFail("expected a conversion")
        }
        XCTAssertEqual(command.inputPath, "Films/Movie.SUP")
        XCTAssertEqual(command.outputPath, "Films/Movie.srt")
        XCTAssertEqual(command.languages, ["en-US"])
        XCTAssertEqual(command.jobs, 4)
        XCTAssertEqual(command.runLimit, 4)
        XCTAssertFalse(command.italics)
        XCTAssertTrue(command.retryIfNoText)
        XCTAssertEqual(command.compute, .automatic)
        XCTAssertEqual(command.handoff, .cgimage)
        XCTAssertFalse(command.benchmark)
    }

    func testExplicitOutputLanguagesAndJobs() throws {
        let parsed = try ConversionCommand.parse([
            "pgs2srt", "--jobs", "2", "/tmp/in.sup", "--lang", "fr-FR", "--lang=de-DE", "/tmp/out.srt"
        ])
        guard case let .convert(command) = parsed else {
            return XCTFail("expected a conversion")
        }
        XCTAssertEqual(command.inputPath, "/tmp/in.sup")
        XCTAssertEqual(command.outputPath, "/tmp/out.srt")
        XCTAssertEqual(command.languages, ["fr-FR", "de-DE"])
        XCTAssertEqual(command.jobs, 2)
        XCTAssertFalse(command.italics)
        XCTAssertEqual(ConversionCommand.defaultOutputPath(for: "notes"), "notes.srt")
        XCTAssertEqual(ConversionCommand.defaultOutputPath(for: "/films/Movie.mkv"), "/films/Movie.srt")

        let withItalics = try ConversionCommand.parse(["pgs2srt", "Movie.sup", "--italics"])
        guard case let .convert(italicCommand) = withItalics else {
            return XCTFail("expected a conversion")
        }
        XCTAssertTrue(italicCommand.italics)
        XCTAssertTrue(italicCommand.retryIfNoText)
        XCTAssertTrue(ConversionCommand.helpText.contains("--italics"))
        XCTAssertTrue(ConversionCommand.helpText.contains("--no-retry"))

        let withoutRetry = try ConversionCommand.parse(["pgs2srt", "Movie.sup", "--no-retry"])
        guard case let .convert(noRetryCommand) = withoutRetry else {
            return XCTFail("expected a conversion")
        }
        XCTAssertFalse(noRetryCommand.retryIfNoText)
        XCTAssertFalse(noRetryCommand.italics)
        XCTAssertTrue(ConversionCommand.helpText.contains("experimental") || ConversionCommand.helpText.contains("Experimental"))
        XCTAssertTrue(ConversionCommand.helpText.contains("--compute"))
        XCTAssertTrue(ConversionCommand.helpText.contains("--handoff"))
        XCTAssertTrue(ConversionCommand.helpText.contains("--benchmark"))
        XCTAssertTrue(ConversionCommand.helpText.contains("Apple Vision"))
    }

    func testComputeHandoffAndBenchmark() throws {
        let parsed = try ConversionCommand.parse([
            "pgs2srt",
            "--compute", "metal-main",
            "--handoff", "ciimage",
            "--benchmark",
            "--jobs", "8",
            "Movie.sup"
        ])
        guard case let .convert(command) = parsed else {
            return XCTFail("expected a conversion")
        }
        XCTAssertEqual(command.compute, .metalMain)
        XCTAssertEqual(command.handoff, .ciimage)
        XCTAssertTrue(command.benchmark)
        XCTAssertEqual(command.jobs, 8)
        XCTAssertEqual(command.runLimit, 1)

        let equals = try ConversionCommand.parse([
            "pgs2srt", "--compute=metal-all", "--handoff=cgimage", "Movie.sup"
        ])
        guard case let .convert(equalCommand) = equals else {
            return XCTFail("expected a conversion")
        }
        XCTAssertEqual(equalCommand.compute, .metalAll)
        XCTAssertEqual(equalCommand.handoff, .cgimage)
        XCTAssertFalse(equalCommand.benchmark)
        XCTAssertEqual(equalCommand.runLimit, 4)

        let jobsOnly = try ConversionCommand.parse(["pgs2srt", "--jobs", "4", "Movie.sup"])
        guard case let .convert(jobsCommand) = jobsOnly else {
            return XCTFail("expected a conversion")
        }
        XCTAssertFalse(jobsCommand.benchmark)
        XCTAssertEqual(jobsCommand.jobs, 4)
        XCTAssertEqual(jobsCommand.runLimit, 4)
    }

    func testUnknownComputeDoesNotRun() {
        XCTAssertThrowsError(try ConversionCommand.parse(["pgs2srt", "a.sup", "--compute", "gpu"])) { error in
            XCTAssertEqual(error as? ConversionCommandError, .invalidCompute("gpu"))
        }
        XCTAssertThrowsError(try ConversionCommand.parse(["pgs2srt", "a.sup", "--compute"])) { error in
            XCTAssertEqual(error as? ConversionCommandError, .missingCompute)
        }
        XCTAssertThrowsError(try ConversionCommand.parse(["pgs2srt", "a.sup", "--handoff", "gpu"])) { error in
            XCTAssertEqual(error as? ConversionCommandError, .invalidHandoff("gpu"))
        }
    }

    func testHelpAndErrors() throws {
        let help = try ConversionCommand.parse(["pgs2srt", "file.sup", "--help"])
        XCTAssertEqual(help, .help)
        XCTAssertThrowsError(try ConversionCommand.parse(["pgs2srt"])) { error in
            XCTAssertEqual(error as? ConversionCommandError, .missingInput)
        }
        XCTAssertThrowsError(try ConversionCommand.parse(["pgs2srt", "a.sup", "--lang"])) { error in
            XCTAssertEqual(error as? ConversionCommandError, .missingLanguage)
        }
        XCTAssertThrowsError(try ConversionCommand.parse(["pgs2srt", "a.sup", "--jobs", "0"])) { error in
            XCTAssertEqual(error as? ConversionCommandError, .invalidJobs("0"))
        }
        XCTAssertThrowsError(try ConversionCommand.parse(["pgs2srt", "a.sup", "--nope"])) { error in
            XCTAssertEqual(error as? ConversionCommandError, .unknownOption("--nope"))
        }
        XCTAssertThrowsError(try ConversionCommand.parse(["pgs2srt", "a.sup", "b.srt", "extra"])) { error in
            XCTAssertEqual(error as? ConversionCommandError, .unexpectedArgument("extra"))
        }
    }

    func testParallelFlagsResolveWorkersAndKeepTheOldPathParse() throws {
        let parsed = try ConversionCommand.parse([
            "pgs2srt",
            "--parallel-cues", "auto",
            "--parallel-files", "2",
            "--jobs", "8",
            "--compute", "metal-main",
            "Films/One.sup",
            "Films/Two.mkv"
        ])
        guard case let .convert(command) = parsed else {
            return XCTFail("expected a conversion")
        }
        XCTAssertEqual(command.parallelCues, .auto)
        XCTAssertEqual(command.parallelFiles, .count(2))
        XCTAssertEqual(command.inputs.map(\.inputPath), ["Films/One.sup", "Films/Two.mkv"])
        XCTAssertEqual(command.inputs.map(\.outputPath), ["Films/One.srt", "Films/Two.srt"])
        let plan = command.resolvedPlan(probedCores: 8)
        // Auto cues for 8 cores is 6. Two file workers make 12 passes, above the cap of 8, so cues drop to 4.
        XCTAssertEqual(plan.cueWorkers, 4)
        XCTAssertEqual(plan.fileWorkers, 2)
        XCTAssertEqual(plan.inFlightCap, 8)
        XCTAssertTrue(plan.ignoresMetal)
        XCTAssertEqual(command.effectiveRoute(plan: plan), .automatic)

        let manual = try ConversionCommand.parse(["pgs2srt", "--parallel-cues=3", "Movie.sup"])
        guard case let .convert(manualCommand) = manual else {
            return XCTFail("expected a conversion")
        }
        XCTAssertEqual(manualCommand.resolvedPlan(probedCores: 16).cueWorkers, 3)
        XCTAssertEqual(manualCommand.resolvedPlan(probedCores: 16).fileWorkers, 1)
        XCTAssertEqual(manualCommand.outputPath, "Movie.srt")

        let benchmark = try ConversionCommand.parse([
            "pgs2srt", "--benchmark", "--parallel-cues", "auto", "--parallel-files", "auto", "--jobs", "8", "Movie.sup"
        ])
        guard case let .convert(benchmarkCommand) = benchmark else {
            return XCTFail("expected a conversion")
        }
        XCTAssertEqual(benchmarkCommand.runLimit, 1)
        let serial = benchmarkCommand.resolvedPlan(probedCores: 16)
        XCTAssertEqual(serial.cueWorkers, 1)
        XCTAssertEqual(serial.fileWorkers, 1)

        XCTAssertTrue(ConversionCommand.helpText.contains("--parallel-cues"))
        XCTAssertTrue(ConversionCommand.helpText.contains("--parallel-files"))
        XCTAssertThrowsError(try ConversionCommand.parse(["pgs2srt", "a.sup", "--parallel-files", "5"])) { error in
            XCTAssertEqual(error as? ConversionCommandError, .invalidParallelFiles("5"))
        }
        XCTAssertThrowsError(try ConversionCommand.parse(["pgs2srt", "a.sup", "--parallel-cues"])) { error in
            XCTAssertEqual(error as? ConversionCommandError, .missingParallelCues)
        }
        XCTAssertThrowsError(try ConversionCommand.parse(["pgs2srt", "a.sup", "--parallel-cues", "0"])) { error in
            XCTAssertEqual(error as? ConversionCommandError, .invalidParallelCues("0"))
        }
    }
}
