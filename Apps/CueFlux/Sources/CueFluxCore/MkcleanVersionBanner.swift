import Foundation

/// Upstream mkclean 0.9.0 prints its version banner, then exits with status -1.
public enum MkcleanVersionBanner: Sendable {
    public static let marker = "0.9.0"
    /// `mkclean.c` sets `Result = -1` after printing `--version`.
    public static let exitStatus: Int32 = -1

    public static func accepts(exitStatus status: Int32, output: String) -> Bool {
        (status == 0 || status == Self.exitStatus) && output.contains(marker)
    }
}
