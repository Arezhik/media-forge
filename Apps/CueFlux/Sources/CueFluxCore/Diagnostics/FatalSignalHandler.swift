import Foundation
#if canImport(Darwin)
import Darwin
#endif

/// Fatal-signal breadcrumb. The handler only calls async-signal-safe functions on a file
/// opened at install time, then restores the default handler and re-raises, so macOS still
/// writes its own crash report. `backtrace_symbols_fd` is best effort.
public enum FatalSignalHandler {
    #if canImport(Darwin)
    public static let signals: [Int32] = [SIGSEGV, SIGBUS, SIGILL, SIGTRAP, SIGABRT, SIGFPE]
    #else
    public static let signals: [Int32] = []
    #endif

    #if canImport(Darwin)
    private enum Slot {
        nonisolated(unsafe) static var fd: Int32 = -1
        nonisolated(unsafe) static var frames: UnsafeMutablePointer<UnsafeMutableRawPointer?>?
        nonisolated(unsafe) static var prefix: UnsafeMutablePointer<UInt8>?
        nonisolated(unsafe) static var prefixCount = 0
        static let frameCapacity: Int32 = 128
        static let altStackSize = 64 * 1024
    }

    /// Opens the breadcrumb for append and installs the handlers on an alternate stack.
    /// Returns false when the file cannot be opened. Call once, early at launch.
    @discardableResult
    public static func install(breadcrumbPath: String) -> Bool {
        let fd = open(breadcrumbPath, O_WRONLY | O_CREAT | O_APPEND, 0o644)
        guard fd >= 0 else { return false }
        let text = Array("Fatal signal ".utf8)
        let prefix = UnsafeMutablePointer<UInt8>.allocate(capacity: text.count)
        prefix.initialize(from: text, count: text.count)
        Slot.prefix = prefix
        Slot.prefixCount = text.count
        Slot.frames = UnsafeMutablePointer<UnsafeMutableRawPointer?>.allocate(capacity: Int(Slot.frameCapacity))
        Slot.fd = fd
        var stack = stack_t()
        stack.ss_sp = UnsafeMutableRawPointer.allocate(byteCount: Slot.altStackSize, alignment: 16)
        stack.ss_size = Slot.altStackSize
        stack.ss_flags = 0
        sigaltstack(&stack, nil)
        for signalNumber in signals {
            var action = sigaction()
            action.__sigaction_u.__sa_handler = { number in FatalSignalHandler.handle(number) }
            action.sa_flags = SA_ONSTACK
            sigemptyset(&action.sa_mask)
            sigaction(signalNumber, &action, nil)
        }
        return true
    }

    private static func handle(_ number: Int32) {
        let fd = Slot.fd
        if fd >= 0 {
            if let prefix = Slot.prefix {
                _ = write(fd, prefix, Slot.prefixCount)
            }
            var digits: (UInt8, UInt8, UInt8) = (0x30, 0x30, 0x0A)
            digits.0 = 0x30 + UInt8(truncatingIfNeeded: (number / 10) % 10)
            digits.1 = 0x30 + UInt8(truncatingIfNeeded: number % 10)
            withUnsafeBytes(of: &digits) { bytes in
                _ = write(fd, bytes.baseAddress, 3)
            }
            if let frames = Slot.frames {
                let count = backtrace(frames, Slot.frameCapacity)
                backtrace_symbols_fd(frames, count, fd)
            }
        }
        signal(number, SIG_DFL)
        raise(number)
    }
    #else
    /// Linux CI stub: no handlers.
    @discardableResult
    public static func install(breadcrumbPath: String) -> Bool {
        false
    }
    #endif
}
