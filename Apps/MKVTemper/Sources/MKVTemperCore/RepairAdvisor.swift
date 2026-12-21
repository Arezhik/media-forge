import Foundation

public struct RepairRecommendation: Equatable {
    public let route: RepairRoute
    public let reasons: [String]
    public let errorCodes: [String]
    public let warningCodes: [String]

    public init(route: RepairRoute, reasons: [String], errorCodes: [String], warningCodes: [String]) {
        self.route = route
        self.reasons = reasons
        self.errorCodes = errorCodes
        self.warningCodes = warningCodes
    }
}

public enum RepairAdvisor {
    /// Picks the strongest catalog route. Manual outranks a remux, which outranks mkclean, which outranks ignore.
    /// An open failure (exit -2) is always manual.
    public static func advise(result: MKValidatorResult, catalog: DiagnosticCatalog) -> RepairRecommendation {
        if result.couldNotOpen || result.exitCode == -2 {
            return RepairRecommendation(
                route: .manual,
                reasons: ["The file could not be opened."],
                errorCodes: uniqueCodes(in: result, severity: .error),
                warningCodes: uniqueCodes(in: result, severity: .warning)
            )
        }

        if result.diagnostics.isEmpty {
            if result.exitCode != 0 {
                return RepairRecommendation(
                    route: .manual,
                    reasons: ["mkvalidator exited with \(result.exitCode) and printed no diagnostics."],
                    errorCodes: [],
                    warningCodes: []
                )
            }
            return RepairRecommendation(
                route: .ignore,
                reasons: ["No diagnostics. No repair needed."],
                errorCodes: [],
                warningCodes: []
            )
        }

        var best = RepairRoute.ignore
        var reasons: [String] = []
        var seen = Set<String>()
        for diagnostic in result.diagnostics {
            if seen.contains(diagnostic.code) {
                continue
            }
            seen.insert(diagnostic.code)
            if let entry = catalog.entry(for: diagnostic.code) {
                reasons.append("\(entry.code): \(entry.title)")
                best = stronger(best, entry.route)
            } else if diagnostic.severity == .error {
                reasons.append("\(diagnostic.code): unknown error")
                best = stronger(best, .manual)
            } else {
                reasons.append("\(diagnostic.code): unknown warning")
                best = stronger(best, .mkclean)
            }
        }

        return RepairRecommendation(
            route: best,
            reasons: reasons,
            errorCodes: uniqueCodes(in: result, severity: .error),
            warningCodes: uniqueCodes(in: result, severity: .warning)
        )
    }

    private static func uniqueCodes(in result: MKValidatorResult, severity: DiagnosticSeverity) -> [String] {
        var seen = Set<String>()
        var codes: [String] = []
        for diagnostic in result.diagnostics where diagnostic.severity == severity {
            if seen.insert(diagnostic.code).inserted {
                codes.append(diagnostic.code)
            }
        }
        return codes.sorted()
    }

    private static func stronger(_ lhs: RepairRoute, _ rhs: RepairRoute) -> RepairRoute {
        rank(rhs) > rank(lhs) ? rhs : lhs
    }

    private static func rank(_ route: RepairRoute) -> Int {
        switch route {
        case .ignore:
            return 0
        case .mkclean:
            return 1
        case .mkvmergeThenMkclean:
            return 2
        case .manual:
            return 3
        }
    }
}
