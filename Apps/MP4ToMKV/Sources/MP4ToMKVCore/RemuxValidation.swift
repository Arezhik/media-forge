import Foundation

/// A conversion counts only when mkvmerge exited 0 (success) or 1 (warnings, same as MKVForge)
/// and the new MKV exists and is not empty.
public enum RemuxValidation {
    public static func isAccepted(exitStatus: Int32, outputByteCount: Int64?) -> Bool {
        guard exitStatus == 0 || exitStatus == 1 else { return false }
        guard let outputByteCount, outputByteCount > 0 else { return false }
        return true
    }
}
