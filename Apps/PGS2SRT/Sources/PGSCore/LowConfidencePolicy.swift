import Foundation

/// Turns an OCR confidence into the 1...100 flag Review already knows how to show.
///
/// A cue is flagged when the setting is on, the cue has text (it is not an OCR
/// failure), and its confidence is below 60%. Confidence is the lowest line
/// confidence Vision already stores on the cue. The `.srt` text does not change.
public enum LowConfidencePolicy {
    /// Lines at this confidence, or higher, are not flagged.
    public static let threshold = 0.6

    /// `nil` when the cue should not be flagged. Otherwise 1...100.
    public static func percent(for confidence: Double?, hasText: Bool, enabled: Bool) -> Int? {
        guard enabled, hasText, let confidence, confidence < threshold else { return nil }
        let rounded = Int((confidence * 100).rounded())
        return min(100, max(1, rounded))
    }
}

/// Queue-row sentences. A low-confidence count is written out; OCR-failed wording stays as it was.
public enum ReviewStatusLine {
    public static func done(
        cueText: String,
        ocrFailed: Int,
        lowConfidence: Int,
        fileName: String,
        needsWriting: Bool
    ) -> String {
        var parts = ["Done", cueText]
        if ocrFailed > 0 {
            parts.append(ocrFailed == 1 ? "1 [OCR failed]" : "\(ocrFailed) [OCR failed]")
        }
        if let phrase = toCheckPhrase(lowConfidence) {
            parts.append(phrase)
        }
        parts.append(fileName)
        if needsWriting {
            parts.append("not saved yet")
        }
        return parts.joined(separator: " · ")
    }

    public static func awaitingReview(cueText: String, lowConfidence: Int) -> String {
        var parts = ["Ready to review", cueText]
        if let phrase = toCheckPhrase(lowConfidence) {
            parts.append(phrase)
        }
        parts.append("not saved yet")
        return parts.joined(separator: " · ")
    }

    /// Nil when there is nothing to check, so the row does not say "0 to check".
    public static func toCheckPhrase(_ count: Int) -> String? {
        guard count > 0 else { return nil }
        return count == 1 ? "1 to check" : "\(count) to check"
    }
}
