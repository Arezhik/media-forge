import Foundation

public enum FixAcceptanceDecision: Equatable {
    case commit
    case unresolved(remainingErrorCodes: [String], remainingWarningCodes: [String], reason: String)
}

public enum FixAcceptance {
    /// Commits only when the file opened, `errorCount` is zero, and cues are at the front.
    /// mkvalidator may exit non-zero for warnings alone, so `exitCode` does not block a commit.
    public static func evaluate(verifyResult: MKValidatorResult, exitCode: Int32) -> FixAcceptanceDecision {
        // `exitCode` stays in the signature because callers have it. Warnings alone can make
        // mkvalidator exit non-zero, so the code is not part of the commit rule.
        _ = exitCode

        if !verifyResult.couldNotOpen && verifyResult.errorCount == 0 && verifyResult.cuesAtFront {
            return .commit
        }

        let errorCodes = codes(in: verifyResult, severity: .error)
        let warningCodes = codes(in: verifyResult, severity: .warning)
        return .unresolved(
            remainingErrorCodes: errorCodes,
            remainingWarningCodes: warningCodes,
            reason: unresolvedReason(verifyResult, errorCodes: errorCodes)
        )
    }

    private static func unresolvedReason(_ result: MKValidatorResult, errorCodes: [String]) -> String {
        if result.errorCount > 0 {
            if let code = errorCodes.first {
                return "\(code) Persist"
            }
            return "Persist"
        }
        if result.couldNotOpen {
            return "Could not open file"
        }
        if !result.cuesAtFront {
            return "Cues not at front"
        }
        return "Unresolved"
    }

    private static func codes(in result: MKValidatorResult, severity: DiagnosticSeverity) -> [String] {
        var seen = Set<String>()
        var found: [String] = []
        for diagnostic in result.diagnostics where diagnostic.severity == severity {
            if seen.insert(diagnostic.code).inserted {
                found.append(diagnostic.code)
            }
        }
        return found
    }
}
