import AppKit
import CueFluxMojaveCore

/// View-based results table for the Mojave main window.
final class ResultsTableController: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let tableView = NSTableView()
    weak var model: AppModel?
    private let header = CheckHeaderView()
    private var updating = false

    func install(in scroll: NSScrollView) {
        tableView.setAccessibilityIdentifier("cueflux.table")
        tableView.rowHeight = 24
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.allowsMultipleSelection = true
        tableView.allowsColumnReordering = true
        tableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        tableView.intercellSpacing = NSSize(width: 8, height: 2)
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.doubleAction = #selector(openClickedRow(_:))
        tableView.autosaveName = "CueFluxResults"
        tableView.autosaveTableColumns = true
        addColumns()
        header.checkbox.target = self
        header.checkbox.action = #selector(headerClick(_:))
        tableView.headerView = header
        tableView.menu = contextMenu()
        scroll.documentView = tableView
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
    }

    func reload() {
        updating = true
        defer { updating = false }
        tableView.reloadData()
        restoreSelection()
        header.apply(model: model)
    }

    /// Repaints only the visible rows whose activity changed. Progress ticks skip the header recount.
    func reloadActivityRows(pathKeys: Set<String>, recountHeader: Bool) {
        guard let model, !pathKeys.isEmpty else { return }
        var indexes = IndexSet()
        for (index, row) in model.visibleRows.enumerated() {
            if pathKeys.contains(row.file.pathKey) || pathKeys.contains(row.file.url.path) {
                indexes.insert(index)
            }
        }
        guard !indexes.isEmpty else { return }
        // `reloadData(forRowIndexes:columnIndexes:)` and `numberOfColumns` are AppKit on macOS 10.6+.
        let columns = IndexSet(integersIn: 0..<tableView.numberOfColumns)
        tableView.reloadData(forRowIndexes: indexes, columnIndexes: columns)
        if recountHeader {
            header.apply(model: model)
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        model?.visibleRows.count ?? 0
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let model, let tableColumn, let item = visibleRow(row) else { return nil }
        switch tableColumn.identifier.rawValue {
        case "check":
            return checkboxCell(item, row: row)
        case "name":
            return labelCell(
                identifier: "cueflux.table.name",
                text: item.file.name,
                alignment: .left,
                tooltip: item.file.url.path,
                monospaced: false,
                secondary: false
            )
        case "folder":
            return labelCell(
                identifier: "cueflux.table.folder",
                text: item.file.relativeFolder,
                alignment: .left,
                tooltip: item.file.relativeFolder,
                monospaced: false,
                secondary: true
            )
        case "size":
            return labelCell(
                identifier: "cueflux.table.size",
                text: FileSizeText.string(item.file.size),
                alignment: .right,
                tooltip: nil,
                monospaced: true,
                secondary: false
            )
        case "cues":
            return cuesCell(item, row: row)
        default:
            return nil
        }
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !updating, let model else { return }
        var ids = Set<ScanRow.ID>()
        let rows = model.visibleRows
        for index in tableView.selectedRowIndexes where index < rows.count {
            ids.insert(rows[index].id)
        }
        if ids != model.selectedIDs {
            model.setSelection(ids)
        }
    }

    func tableView(_ tableView: NSTableView, didClick tableColumn: NSTableColumn) {
        guard let model, let column = sortColumn(tableColumn.identifier) else { return }
        let current = ScanRow.column(in: model.sortOrder)
        let ascending = current?.0 == column ? current?.1 == false : true
        let order = [ScanRow.comparator(column: column, ascending: ascending)]
        model.sortOrder = order
        model.persistSort(order)
    }

    private func addColumns() {
        append(id: "check", title: "", width: 30, min: 30, max: 30, sort: nil)
        append(id: "name", title: "Name", width: 360, min: 200, max: 10_000, sort: "name")
        append(id: "folder", title: "Folder", width: 220, min: 140, max: 360, sort: "folder")
        append(id: "size", title: "Size", width: 90, min: 80, max: 120, sort: "size")
        append(id: "cues", title: "Cues", width: 230, min: 140, max: 320, sort: "cues")
    }

    private func append(id: String, title: String, width: CGFloat, min: CGFloat, max: CGFloat, sort: String?) {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
        column.title = title
        column.width = width
        column.minWidth = min
        column.maxWidth = max
        column.resizingMask = id == "check" ? [] : .userResizingMask
        if let sort {
            column.sortDescriptorPrototype = NSSortDescriptor(key: sort, ascending: true)
        }
        tableView.addTableColumn(column)
    }

    func visibleRow(_ row: Int) -> ScanRow? {
        guard let rows = model?.visibleRows, row >= 0, row < rows.count else { return nil }
        return rows[row]
    }

    private func restoreSelection() {
        guard let model else { return }
        var indexes = IndexSet()
        for (index, row) in model.visibleRows.enumerated() where model.selectedIDs.contains(row.id) {
            indexes.insert(index)
        }
        tableView.selectRowIndexes(indexes, byExtendingSelection: false)
        applySortArrow()
    }

    private func applySortArrow() {
        guard let model, let (column, ascending) = ScanRow.column(in: model.sortOrder) else { return }
        let key: String
        switch column {
        case .name: key = "name"
        case .folder: key = "folder"
        case .size: key = "size"
        case .cues: key = "cues"
        }
        tableView.sortDescriptors = [NSSortDescriptor(key: key, ascending: ascending)]
    }

    private func sortColumn(_ identifier: NSUserInterfaceItemIdentifier) -> ScanSortColumn? {
        switch identifier.rawValue {
        case "name": return .name
        case "folder": return .folder
        case "size": return .size
        case "cues": return .cues
        default: return nil
        }
    }

    private func contextMenu() -> NSMenu {
        let menu = NSMenu()
        let show = NSMenuItem(title: "Show in Finder", action: #selector(showInFinder(_:)), keyEquivalent: "")
        show.target = self
        let copy = NSMenuItem(title: "Copy Path", action: #selector(copyPath(_:)), keyEquivalent: "")
        copy.target = self
        menu.addItem(show)
        menu.addItem(copy)
        return menu
    }

    @objc private func showInFinder(_ sender: Any?) {
        guard let row = clickedRow() else { return }
        model?.showInFinder(row)
    }

    @objc private func copyPath(_ sender: Any?) {
        guard let row = clickedRow() else { return }
        model?.copyPath(row.file.url.path)
    }

    @objc private func openClickedRow(_ sender: Any?) {
        guard let row = clickedRow() else { return }
        model?.showInFinder(row)
    }

    @objc private func headerClick(_ sender: Any?) {
        model?.headerCheckClick()
    }

    private func clickedRow() -> ScanRow? {
        visibleRow(tableView.clickedRow)
    }
}
