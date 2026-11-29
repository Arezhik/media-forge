import AppKit
import Quartz

/// Space previews the selected videos. The panel asks the application delegate
/// for control; the delegate points it here.
final class SubtitleQuickLook: NSObject, QLPreviewPanelDataSource {
    static let shared = SubtitleQuickLook()

    private let lock = NSLock()
    private var items: [URL] = []

    var isEmpty: Bool {
        lock.lock()
        defer { lock.unlock() }
        return items.isEmpty
    }

    func present(paths: [String]) {
        let urls = paths.map { URL(fileURLWithPath: $0) }
        lock.lock()
        items = urls
        lock.unlock()
        guard !urls.isEmpty, let panel = QLPreviewPanel.shared() else { return }
        panel.dataSource = self
        panel.reloadData()
        panel.makeKeyAndOrderFront(nil)
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return items.count
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        lock.lock()
        defer { lock.unlock() }
        guard items.indices.contains(index) else { return nil }
        return items[index] as NSURL
    }
}
