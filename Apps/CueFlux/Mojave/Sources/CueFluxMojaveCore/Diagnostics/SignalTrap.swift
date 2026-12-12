import Foundation
#if canImport(Darwin)
import Darwin

/// Filled once by `SignalTrap.arm`; the handler only reads it.
private enum TrapStorage {
    static var descriptor: Int32 = -1
    static var frames: UnsafeMutablePointer<UnsafeMutableRawPointer?>?
    static var label: UnsafeMutablePointer<CChar>?
    static var labelLength = 0
    static let frameLimit: Int32 = 128
}

/// Async-signal-safe only: write(2) to the pre-opened file, backtrace_symbols_fd (best effort),
/// then the default action and re-raise so macOS still writes its own report.
private func trapFatalSignal(_ code: Int32) {
    let descriptor = TrapStorage.descriptor
    if descriptor >= 0 {
        if let label = TrapStorage.label {
            _ = write(descriptor, label, TrapStorage.labelLength)
        }
        var text: (UInt8, UInt8, UInt8) = (
            UInt8(truncatingIfNeeded: 48 + (code / 10) % 10),
            UInt8(truncatingIfNeeded: 48 + code % 10),
            10
        )
        withUnsafePointer(to: &text) { pointer in
            _ = write(descriptor, pointer, 3)
        }
        if let frames = TrapStorage.frames {
            backtrace_symbols_fd(frames, backtrace(frames, TrapStorage.frameLimit), descriptor)
        }
    }
    signal(code, SIG_DFL)
    raise(code)
}

public enum SignalTrap {
    public static let watched: [Int32] = [SIGSEGV, SIGBUS, SIGILL, SIGTRAP, SIGABRT, SIGFPE]

    /// Opens the crash file for append and installs the handler on its own stack. False if the file will not open.
    @discardableResult
    public static func arm(writingTo path: String) -> Bool {
        let descriptor = open(path, O_WRONLY | O_CREAT | O_APPEND, 0o644)
        if descriptor < 0 { return false }
        TrapStorage.label = strdup("Fatal signal ")
        TrapStorage.labelLength = 13
        TrapStorage.frames = UnsafeMutablePointer<UnsafeMutableRawPointer?>.allocate(capacity: Int(TrapStorage.frameLimit))
        TrapStorage.descriptor = descriptor
        let stackBytes = 64 * 1024
        var altStack = stack_t(ss_sp: UnsafeMutableRawPointer.allocate(byteCount: stackBytes, alignment: 16), ss_size: stackBytes, ss_flags: 0)
        sigaltstack(&altStack, nil)
        for code in watched {
            var action = sigaction()
            action.__sigaction_u.__sa_handler = trapFatalSignal
            action.sa_flags = SA_ONSTACK
            sigemptyset(&action.sa_mask)
            sigaction(code, &action, nil)
        }
        return true
    }
}
#else
public enum SignalTrap {
    public static let watched: [Int32] = []

    /// Linux builds have no handler.
    @discardableResult
    public static func arm(writingTo path: String) -> Bool {
        return false
    }
}
#endif
