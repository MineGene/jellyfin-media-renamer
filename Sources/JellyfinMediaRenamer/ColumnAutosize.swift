import AppKit

/// Double-clicking a column divider in the header sizes the column to its widest value, as in
/// Finder. NSTableView only does this through its delegate, which SwiftUI's Table leaves out,
/// so a local event monitor spots the double-click and sets the column width.
@MainActor
enum ColumnAutosize {
    /// `width` returns the widest content of a column, by header title; nil leaves it alone.
    static func install(width: @escaping @MainActor @Sendable (String) -> CGFloat?) -> Any? {
        NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
            if event.clickCount == 2 {
                MainActor.assumeIsolated { fit(event, width) }
            }
            return event
        }
    }

    static func remove(_ monitor: Any?) {
        if let monitor { NSEvent.removeMonitor(monitor) }
    }

    /// Width of `text` in the table's body font.
    static func textWidth(_ text: String) -> CGFloat {
        let font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        return ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    private static func fit(_ event: NSEvent, _ width: (String) -> CGFloat?) {
        guard let content = event.window?.contentView,
            let header = header(at: content.hitTest(event.locationInWindow)),
            let table = header.tableView
        else { return }
        let x = header.convert(event.locationInWindow, from: nil).x
        // The divider belongs to the column on its left.
        let index = table.tableColumns.indices.last { index in
            let rect = header.headerRect(ofColumn: index)
            return !table.tableColumns[index].isHidden && rect.width > 0 && abs(rect.maxX - x) <= 4
        }
        guard let index else { return }
        let column = table.tableColumns[index]
        let title = column.headerCell.stringValue
        guard let content = width(title) else { return }
        // Cell padding, plus room for the sort arrow in the header.
        let wanted = max(content + 16, textWidth(title) + 32)
        column.width = min(max(wanted, column.minWidth), column.maxWidth)
    }

    private static func header(at view: NSView?) -> NSTableHeaderView? {
        var view = view
        while let current = view {
            if let header = current as? NSTableHeaderView { return header }
            view = current.superview
        }
        return nil
    }
}
