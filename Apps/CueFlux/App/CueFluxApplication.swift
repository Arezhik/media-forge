import AppKit
import CueFluxCore
import MediaCore

/// Logs exceptions AppKit catches and reports without quitting. Set as NSPrincipalClass in Info.plist.
/// Stays in the app module so `$(PRODUCT_MODULE_NAME).CueFluxApplication` still resolves.
final class CueFluxApplication: NSApplication {
    override func reportException(_ exception: NSException) {
        DebugLog.shared.record(
            .error,
            CrashBreadcrumb.reportedExceptionLine(name: exception.name.rawValue, reason: exception.reason),
            isError: true
        )
        super.reportException(exception)
    }
}
