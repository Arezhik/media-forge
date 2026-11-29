import XCTest
import PGSCore

final class LowConfidencePolicyTests: XCTestCase {
    func testPercentFollowsTheThresholdTextAndTheSetting() {
        XCTAssertEqual(LowConfidencePolicy.percent(for: 0.5, hasText: true, enabled: true), 50)
        XCTAssertEqual(LowConfidencePolicy.percent(for: 0.3, hasText: true, enabled: true), 30)
        XCTAssertNil(LowConfidencePolicy.percent(for: 1.0, hasText: true, enabled: true))
        XCTAssertNil(LowConfidencePolicy.percent(for: 0.6, hasText: true, enabled: true))
        XCTAssertNil(LowConfidencePolicy.percent(for: nil, hasText: true, enabled: true))
        XCTAssertNil(LowConfidencePolicy.percent(for: 0.3, hasText: false, enabled: true))
        XCTAssertNil(LowConfidencePolicy.percent(for: 0.3, hasText: true, enabled: false))
        XCTAssertEqual(LowConfidencePolicy.percent(for: 0, hasText: true, enabled: true), 1)
        XCTAssertEqual(LowConfidencePolicy.percent(for: 0.004, hasText: true, enabled: true), 1)
    }

    func testCapturedCuesAreFlaggedAtTheDefaultAndNotWhenTheSettingIsOff() throws {
        let result = sampleResult()
        let flagged = CueDocument.fromTranscription(result)
        XCTAssertEqual(flagged.cues.map(\.lowConfidencePercent), [50, nil, 30, nil, nil])
        XCTAssertTrue(flagged.cues[0].showsLowConfidence)
        XCTAssertFalse(flagged.cues[1].showsLowConfidence)
        XCTAssertTrue(flagged.cues[2].showsLowConfidence)
        XCTAssertFalse(flagged.cues[3].showsLowConfidence)
        XCTAssertFalse(flagged.cues[4].showsLowConfidence)
        XCTAssertTrue(flagged.cues[4].showsOCRFailure)
        XCTAssertEqual(flagged.lowConfidenceCount, 2)
        XCTAssertEqual(flagged.ocrFailedCount, 1)

        let quiet = CueDocument.fromTranscription(result, flagLowConfidence: false)
        XCTAssertTrue(quiet.cues.allSatisfy { $0.lowConfidencePercent == nil })
        XCTAssertEqual(quiet.lowConfidenceCount, 0)
        XCTAssertFalse(quiet.cues.contains { $0.showsLowConfidence })
        XCTAssertEqual(try flagged.srtText(), try quiet.srtText())
    }

    func testPackUsesTheSameFlagAndLeavesTheSRTBytesAlone() throws {
        let result = sampleResult()
        let on = ReviewArchive.pack(result, flagLowConfidence: true)
        let off = ReviewArchive.pack(result, flagLowConfidence: false)
        XCTAssertEqual(on.document.cues.map(\.lowConfidencePercent), [50, nil, 30, nil, nil])
        XCTAssertTrue(off.document.cues.allSatisfy { $0.lowConfidencePercent == nil })
        XCTAssertEqual(on.srt, off.srt)
        XCTAssertEqual(on.srt, result.srt)
        XCTAssertEqual(try on.document.srtText(), try off.document.srtText())
        XCTAssertNil(on.pictureDirectory)
    }

    func testSixLowLinesCountAsSixToCheckAndNoneDoesNot() {
        let low = (0..<6).map { index in
            captured(text: "Line \(index)", confidence: 0.5, start: UInt32(index))
        }
        let document = CueDocument.fromTranscription(transcription(captured: low))
        XCTAssertEqual(document.lowConfidenceCount, 6)
        XCTAssertEqual(ReviewProblemBadge.make(ocrFailed: 0, lowConfidence: document.lowConfidenceCount)?.label, "6 to check")
        XCTAssertEqual(
            ReviewStatusLine.done(
                cueText: "812 cues",
                ocrFailed: 0,
                lowConfidence: document.lowConfidenceCount,
                fileName: "Movie.srt",
                needsWriting: false
            ),
            "Done · 812 cues · 6 to check · Movie.srt"
        )
        XCTAssertEqual(
            ReviewStatusLine.awaitingReview(cueText: "812 cues", lowConfidence: 6),
            "Ready to review · 812 cues · 6 to check · not saved yet"
        )

        let clear = CueDocument.fromTranscription(transcription(captured: [
            captured(text: "Sure", confidence: 1, start: 0)
        ]))
        XCTAssertEqual(clear.lowConfidenceCount, 0)
        XCTAssertNil(ReviewProblemBadge.make(ocrFailed: 0, lowConfidence: clear.lowConfidenceCount))
        XCTAssertNil(ReviewStatusLine.toCheckPhrase(0))
        XCTAssertEqual(
            ReviewStatusLine.done(
                cueText: "1 cue",
                ocrFailed: 0,
                lowConfidence: 0,
                fileName: "Movie.srt",
                needsWriting: false
            ),
            "Done · 1 cue · Movie.srt"
        )
        XCTAssertEqual(
            ReviewStatusLine.done(
                cueText: "4 cues",
                ocrFailed: 1,
                lowConfidence: 0,
                fileName: "Movie.srt",
                needsWriting: false
            ),
            "Done · 4 cues · 1 [OCR failed] · Movie.srt"
        )
    }

    func testFlagPreferenceDefaultsOnAndRoundTripsOff() {
        XCTAssertTrue(ConversionPreferences.default.flagLowConfidence)
        let suite = "pgs2srt.tests.flag.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        XCTAssertTrue(ConversionPreferenceStore.load(from: defaults).flagLowConfidence)

        var off = ConversionPreferences.default
        off.flagLowConfidence = false
        ConversionPreferenceStore.save(off, to: defaults)
        XCTAssertFalse(ConversionPreferenceStore.load(from: defaults).flagLowConfidence)
        XCTAssertFalse(defaults.bool(forKey: ConversionPreferenceKey.flagLowConfidence))

        defaults.removeObject(forKey: ConversionPreferenceKey.flagLowConfidence)
        XCTAssertTrue(ConversionPreferenceStore.load(from: defaults).flagLowConfidence)
    }

    private func sampleResult() -> TranscriptionResult {
        transcription(captured: [
            captured(text: "Half", confidence: 0.5, start: 0),
            captured(text: "Sure", confidence: 1.0, start: 1),
            captured(text: "Low", confidence: 0.3, start: 2),
            captured(text: "Unknown", confidence: nil, start: 3),
            captured(text: "", failure: "no text recognized", confidence: 0.2, start: 4)
        ])
    }

    private func transcription(captured: [CapturedReviewCue]) -> TranscriptionResult {
        let cues = captured.map { item in
            SRTCue(startPTS: item.startPTS, endPTS: item.endPTS, text: item.text.isEmpty ? "[OCR failed: \(item.failureMessage ?? "")]" : item.text)
        }
        return TranscriptionResult(cues: cues, failures: [], srt: "same-bytes", captured: captured)
    }

    private func captured(
        text: String,
        failure: String? = nil,
        confidence: Double?,
        start: UInt32
    ) -> CapturedReviewCue {
        CapturedReviewCue(
            startPTS: start * 90_000,
            endPTS: (start + 1) * 90_000,
            text: text,
            failureMessage: failure,
            confidence: confidence
        )
    }
}
