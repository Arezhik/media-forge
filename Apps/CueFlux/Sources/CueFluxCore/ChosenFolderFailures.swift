extension OptimizeFailure {
    public static func anotherFolderUnavailable(displayName: String) -> OptimizeFailure {
        OptimizeFailure(
            tag: OptimizeFailureTag.replace,
            detail: "“\(displayName)” isn’t available. The original wasn’t changed and the copy was deleted. Reconnect and try again. Later files fail the same way."
        )
    }

    public static func anotherFolderMoveFailed(displayName: String, reason: String) -> OptimizeFailure {
        OptimizeFailure(
            tag: OptimizeFailureTag.replace,
            detail: "The original couldn’t be moved to “\(displayName)”: \(reason). Nothing was replaced and the copy was deleted."
        )
    }
}
