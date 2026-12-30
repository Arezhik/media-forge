import AppKit
import os
import Quartz

/// Space previews the selected videos. The panel asks the application delegate
/// for control; the delegate points it here.
///
/// Quick Look calls the data-source methods off the main actor. The URL list
/// lives in a Sendable lock so those methods can be nonisolated.
@MainActor
public final class SubtitleQuickLook: NSObject, QLPreviewPanelDataSource {
    public static let shared = SubtitleQuickLook()

    private nonisolated let items = OSAllocatedUnfairLock<[URL]>(initialState: [])

    public var isEmpty: Bool {
        items.withLock { $0.isEmpty }
    }

    public func present(paths: [String]) {
        let urls = paths.map { URL(fileURLWithPath: $0) }
        items.withLock { $0 = urls }
        guard !urls.isEmpty, let panel = QLPreviewPanel.shared() else { return }
        panel.dataSource = self
        panel.reloadData()
        panel.makeKeyAndOrderFront(nil)
    }

    nonisolated public func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        items.withLock { $0.count }
    }

    nonisolated public func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        let url: URL? = items.withLock { stored in
            guard stored.indices.contains(index) else { return nil }
            return stored[index]
        }
        return url.map { $0 as NSURL }
    }
}
