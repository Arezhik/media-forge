import Foundation

public enum RepairTool: String, Equatable {
    case mkclean
    case mkvmerge
}

public struct RepairStep: Equatable {
    public let tool: RepairTool
    /// Relative ASCII filenames. Bare mkclean takes input then output, with no mode flags.
    public let arguments: [String]
    public let label: String

    public init(tool: RepairTool, arguments: [String], label: String) {
        self.tool = tool
        self.arguments = arguments
        self.label = label
    }
}

public struct RepairPlan: Equatable {
    public let route: RepairRoute
    public let steps: [RepairStep]

    public init(route: RepairRoute, steps: [RepairStep]) {
        self.route = route
        self.steps = steps
    }

    /// Builds the tool steps for a route.
    /// `.mkclean` is bare (`input` `output`): no `--optimize`, `--optimize_nv`, or `--remux`.
    /// `.mkvmergeThenMkclean` remuxes to the intermediate name, then runs that same bare mkclean.
    public static func plan(
        for route: RepairRoute,
        inputName: String,
        intermediateName: String,
        outputName: String
    ) -> RepairPlan {
        switch route {
        case .mkclean:
            return RepairPlan(
                route: route,
                steps: [
                    RepairStep(
                        tool: .mkclean,
                        arguments: [inputName, outputName],
                        label: "mkclean"
                    )
                ]
            )
        case .mkvmergeThenMkclean:
            return RepairPlan(
                route: route,
                steps: [
                    RepairStep(
                        tool: .mkvmerge,
                        arguments: ["-o", intermediateName, inputName],
                        label: "mkvmerge"
                    ),
                    RepairStep(
                        tool: .mkclean,
                        arguments: [intermediateName, outputName],
                        label: "mkclean"
                    ),
                ]
            )
        case .manual, .ignore:
            return RepairPlan(route: route, steps: [])
        }
    }

    /// Escalates a bare mkclean pass when the tool failed, verification could not open the file,
    /// or errors remain. A missing verify result counts as an error.
    public static func shouldEscalate(
        from route: RepairRoute,
        mkcleanExitCode: Int32,
        verifyResult: MKValidatorResult?
    ) -> Bool {
        route == .mkclean
            && (mkcleanExitCode != 0
                || (verifyResult?.errorCount ?? 1) > 0
                || verifyResult?.couldNotOpen == true)
    }
}
