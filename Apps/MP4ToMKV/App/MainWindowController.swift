import AppKit
import MP4ToMKVCore

private struct FileRow {
    var url: URL
    var name: String
    var folder: String
    var status: String
}

final class MainWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    private let sourceButton = NSButton(title: "Choose Source Folder…", target: nil, action: nil)
    private let backupButton = NSButton(title: "Choose Backup Folder…", target: nil, action: nil)
    private let startButton = NSButton(title: "Start", target: nil, action: nil)
    private let sourceLabel = NSTextField(labelWithString: "No source folder")
    private let backupLabel = NSTextField(labelWithString: "No backup folder")
    private let statusLabel = NSTextField(labelWithString: "")
    private let tableView = NSTableView()
    private var sourceFolder: URL?
    private var backupFolder: URL?
    private var rows: [FileRow] = []
    private var running = false
    private var cancellation: ConversionCancellation?
    private let workQueue = DispatchQueue(label: "mp4tomkv.convert")

    init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 520),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "MP4 to MKV"
        window.identifier = NSUserInterfaceItemIdentifier("mp4tomkv.main")
        super.init(window: window)
        window.delegate = self
        build()
        window.center()
        refreshToolStatus(fileNote: nil)
    }

    required init?(coder: NSCoder) {
        nil
    }

    func chooseSourceFolder(_ sender: Any?) {
        guard !running else { return }
        FilePanels.chooseFolder(
            title: "Source Folder",
            message: "Choose the folder that contains the .mp4 and .m4v files.",
            prompt: "Choose",
            directoryURL: sourceFolder,
            attachedTo: window
        ) { [weak self] url in
            guard let self, let url else { return }
            self.sourceFolder = url
            self.sourceLabel.stringValue = url.path
            self.scan(url)
        }
    }

    func chooseBackupFolder(_ sender: Any?) {
        guard !running else { return }
        FilePanels.chooseFolder(
            title: "Backup Folder",
            message: "Original files are moved here after a good conversion. Subfolders are kept.",
            prompt: "Choose",
            directoryURL: backupFolder,
            attachedTo: window
        ) { [weak self] url in
            guard let self, let url else { return }
            self.backupFolder = url
            self.backupLabel.stringValue = url.path
            self.refreshToolStatus(fileNote: self.fileNote)
        }
    }

    func startConversion(_ sender: Any?) {
        if running {
            cancelConversion(sender)
            return
        }
        guard let sourceFolder, let backupFolder else {
            setStatus("Choose a source folder and a backup folder.")
            return
        }
        if sourceFolder.standardizedFileURL.path == backupFolder.standardizedFileURL.path {
            setStatus("Choose a backup folder that is not the source folder.")
            return
        }
        guard !rows.isEmpty else {
            setStatus("No .mp4 or .m4v files to convert.")
            return
        }
        guard let tool = MKVMergeLocator.locateInstalled() else {
            setStatus(MKVMergeLocator.missingMessage)
            return
        }
        running = true
        let cancellation = ConversionCancellation()
        self.cancellation = cancellation
        startButton.title = "Cancel"
        setButtonsEnabled(false)
        startButton.isEnabled = true
        let files = rows.map(\.url)
        for index in rows.indices {
            rows[index].status = "Waiting"
        }
        tableView.reloadData()
        let converter = FileConverter()
        enqueue { [weak self] in
            var converted = 0
            var failed = 0
            for (index, file) in files.enumerated() {
                DispatchQueue.main.async {
                    guard let self, self.rows.indices.contains(index) else { return }
                    self.rows[index].status = "Converting"
                    self.tableView.reloadData()
                    self.setStatus("Converting \(index + 1) of \(files.count)")
                }
                let status = converter.convert(
                    file: file,
                    sourceRoot: sourceFolder,
                    backupRoot: backupFolder,
                    mkvmergePath: tool,
                    cancellation: cancellation
                )
                let label: String
                switch status {
                case .converted:
                    converted += 1
                    label = "Converted"
                case .failed:
                    failed += 1
                    label = "Failed"
                case .cancelled:
                    label = "Cancelled"
                }
                DispatchQueue.main.async {
                    guard let self, self.rows.indices.contains(index) else { return }
                    self.rows[index].status = label
                    self.tableView.reloadData()
                }
                if cancellation.isCancelled { break }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.running = false
                self.cancellation = nil
                self.startButton.title = "Start"
                self.setButtonsEnabled(true)
                if cancellation.isCancelled {
                    self.setStatus("Cancelled. \(converted) converted, \(failed) failed.")
                    for index in self.rows.indices where self.rows[index].status == "Waiting" {
                        self.rows[index].status = "Cancelled"
                    }
                    self.tableView.reloadData()
                } else {
                    self.setStatus("Finished. \(converted) converted, \(failed) failed.")
                }
            }
        }
    }

    func cancelConversion(_ sender: Any?) {
        guard running else { return }
        cancellation?.cancel()
        startButton.title = "Cancelling…"
        startButton.isEnabled = false
        setStatus("Cancelling conversion…")
    }

    private func scan(_ folder: URL) {
        setStatus("Scanning…")
        enqueue { [weak self] in
            let scanned: [ScannedFile]
            let failed: Bool
            do {
                scanned = try FolderScanner().scan(folder: folder)
                failed = false
            } catch {
                scanned = []
                failed = true
            }
            DispatchQueue.main.async {
                guard let self, self.sourceFolder?.path == folder.path else { return }
                if failed {
                    self.rows = []
                    self.tableView.reloadData()
                    self.setStatus("The source folder could not be read.")
                    return
                }
                self.rows = scanned.map { file in
                    FileRow(
                        url: file.url,
                        name: file.name,
                        folder: file.relativeFolder.isEmpty ? "—" : file.relativeFolder,
                        status: "Waiting"
                    )
                }
                self.tableView.reloadData()
                self.refreshToolStatus(fileNote: self.fileNote)
            }
        }
    }

    private var fileNote: String? {
        if rows.isEmpty { return "No .mp4 or .m4v files in this folder." }
        let count = rows.count
        return count == 1 ? "1 file ready." : "\(count) files ready."
    }

    private func refreshToolStatus(fileNote: String?) {
        if MKVMergeLocator.locateInstalled() == nil {
            if let fileNote {
                setStatus(MKVMergeLocator.missingMessage + " " + fileNote)
            } else {
                setStatus(MKVMergeLocator.missingMessage)
            }
            return
        }
        if let fileNote {
            setStatus(fileNote)
        }
    }

    private func setStatus(_ text: String) {
        statusLabel.stringValue = text
    }

    private func setButtonsEnabled(_ enabled: Bool) {
        sourceButton.isEnabled = enabled
        backupButton.isEnabled = enabled
        startButton.isEnabled = enabled
    }

    /// One queue for scan and convert so a file is never converted twice at once.
    /// The call is written so the 10.14 API check still sees GCD, not Swift concurrency.
    private func enqueue(_ work: @escaping () -> Void) {
        (workQueue as DispatchQueue).async(execute: work)
    }

    private func build() {
        guard let window, let root = window.contentView else { return }
        sourceButton.target = self
        sourceButton.action = #selector(sourcePressed(_:))
        sourceButton.identifier = NSUserInterfaceItemIdentifier("mp4tomkv.sourceFolder")
        backupButton.target = self
        backupButton.action = #selector(backupPressed(_:))
        backupButton.identifier = NSUserInterfaceItemIdentifier("mp4tomkv.backupFolder")
        startButton.target = self
        startButton.action = #selector(startPressed(_:))
        startButton.identifier = NSUserInterfaceItemIdentifier("mp4tomkv.start")
        startButton.keyEquivalent = "\r"

        sourceLabel.lineBreakMode = .byTruncatingMiddle
        backupLabel.lineBreakMode = .byTruncatingMiddle
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.identifier = NSUserInterfaceItemIdentifier("mp4tomkv.status")

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        scroll.identifier = NSUserInterfaceItemIdentifier("mp4tomkv.fileList")
        configureTable()
        scroll.documentView = tableView

        let views = [sourceButton, sourceLabel, backupButton, backupLabel, scroll, startButton, statusLabel]
        for view in views {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        // Activate only after every view is in the window. Earlier activation throws.
        NSLayoutConstraint.activate([
            sourceButton.topAnchor.constraint(equalTo: root.topAnchor, constant: 20),
            sourceButton.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            sourceLabel.centerYAnchor.constraint(equalTo: sourceButton.centerYAnchor),
            sourceLabel.leadingAnchor.constraint(equalTo: sourceButton.trailingAnchor, constant: 12),
            sourceLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),

            backupButton.topAnchor.constraint(equalTo: sourceButton.bottomAnchor, constant: 8),
            backupButton.leadingAnchor.constraint(equalTo: sourceButton.leadingAnchor),
            backupLabel.centerYAnchor.constraint(equalTo: backupButton.centerYAnchor),
            backupLabel.leadingAnchor.constraint(equalTo: backupButton.trailingAnchor, constant: 12),
            backupLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),

            scroll.topAnchor.constraint(equalTo: backupButton.bottomAnchor, constant: 16),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),

            startButton.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 16),
            startButton.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            startButton.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -20),

            statusLabel.centerYAnchor.constraint(equalTo: startButton.centerYAnchor),
            statusLabel.leadingAnchor.constraint(equalTo: startButton.trailingAnchor, constant: 12),
            statusLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
        ])
        sourceLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        backupLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    private func configureTable() {
        tableView.headerView = NSTableHeaderView()
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.allowsMultipleSelection = false
        tableView.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        tableView.dataSource = self
        tableView.delegate = self
        addColumn("name", title: "File", width: 280)
        addColumn("folder", title: "Folder", width: 200)
        addColumn("status", title: "Status", width: 140)
    }

    private func addColumn(_ identifier: String, title: String, width: CGFloat) {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(identifier))
        column.title = title
        column.width = width
        column.minWidth = 80
        tableView.addTableColumn(column)
    }

    @objc private func sourcePressed(_ sender: Any?) { chooseSourceFolder(sender) }
    @objc private func backupPressed(_ sender: Any?) { chooseBackupFolder(sender) }
    @objc private func startPressed(_ sender: Any?) { startConversion(sender) }

    func numberOfRows(in tableView: NSTableView) -> Int {
        rows.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let identifier = tableColumn?.identifier ?? NSUserInterfaceItemIdentifier("name")
        let cell: NSTableCellView
        if let reused = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTableCellView {
            cell = reused
        } else {
            cell = NSTableCellView()
            cell.identifier = identifier
            let field = NSTextField(labelWithString: "")
            field.translatesAutoresizingMaskIntoConstraints = false
            field.lineBreakMode = .byTruncatingMiddle
            cell.addSubview(field)
            cell.textField = field
            NSLayoutConstraint.activate([
                field.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                field.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
                field.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
        }
        let item = rows[row]
        switch identifier.rawValue {
        case "folder":
            cell.textField?.stringValue = item.folder
        case "status":
            cell.textField?.stringValue = item.status
        default:
            cell.textField?.stringValue = item.name
        }
        return cell
    }
}

extension MainWindowController: NSWindowDelegate {}
