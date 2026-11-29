import Foundation
import PGSCore
#if DEBUG
import OSLog
#endif

/// Debug-only Console trace for issue #36.
///
/// Filter `subsystem:com.pgs2srt.PGS2SRT category:ScopeDiag`. Release builds
/// drop the line before it is formatted. Cue text is never an argument.
enum ScopeDiagLog {
    #if DEBUG
    private static let logger = Logger(subsystem: ScopeDiag.subsystem, category: ScopeDiag.category)

    static func record(_ event: @autoclosure () -> ScopeDiag.Event) {
        let line = ScopeDiag.line(event())
        logger.info("\(line, privacy: .public)")
    }
    #else
    static func record(_: @autoclosure () -> ScopeDiag.Event) {}
    #endif
}
