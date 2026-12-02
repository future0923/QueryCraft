import AppKit

/// Keep detached columns in their display slots. All native selection, drawing,
/// clipboard and editing paths continue to use contiguous visible coordinates.
@MainActor
final class WorkspaceGridVisibleColumns {
    private(set) var configuration: WorkspaceGridColumnVisibility?
    private var ordered: [NSTableColumn] = []
    private weak var rowNumber: NSTableColumn?

    func completeOrder(in table: NSTableView) -> [NSTableColumn] {
        let visible = table.tableColumns
        guard !ordered.isEmpty else { return visible }
        let attached = Set(visible.map(ObjectIdentifier.init))
        var reordered = visible.makeIterator()
        return ordered.map { attached.contains(ObjectIdentifier($0)) ? (reordered.next() ?? $0) : $0 }
    }

    func apply(_ next: WorkspaceGridColumnVisibility?, in table: WorkspaceDirectDrawTableView,
               willChange: () -> Void) -> Bool {
        let rebuilt = rowNumber !== table.tableColumns.first
        guard configuration != next || rebuilt else { return false }
        rowNumber = table.tableColumns.first
        let previouslyHidden = configuration?.hidden ?? []
        configuration = next
        if rebuilt { ordered = [] }
        let hidden = next?.hidden ?? []
        guard !hidden.isEmpty || (!rebuilt && !previouslyHidden.isEmpty) else { return false }
        ordered = completeOrder(in: table)
        willChange()
        let selection = table.gridSelection
        let previousColumns = table.tableColumns
        let rows = table.selectedDataRowIndexesForActions
        table.clearGridSelection()
        var visibleIndex = 0
        for column in ordered {
            let sourceIndex = table.workspaceDataSource?.workspaceTableView(table, dataColumnIndexFor: column.identifier)
            let attached = table.column(withIdentifier: column.identifier)
            if let sourceIndex, hidden.contains(sourceIndex) {
                if attached >= 0 { table.removeTableColumn(column) }
            } else {
                if attached < 0 {
                    table.addTableColumn(column)
                    table.moveColumn(table.numberOfColumns - 1, toColumn: visibleIndex)
                }
                visibleIndex += 1
            }
        }
        if hidden.isEmpty { ordered = [] }
        func remap(_ coordinate: WorkspaceGridCoordinate?) -> WorkspaceGridCoordinate? {
            guard let coordinate, previousColumns.indices.contains(coordinate.column) else { return nil }
            let index = table.column(withIdentifier: previousColumns[coordinate.column].identifier)
            return index < 0 ? nil : .init(row: coordinate.row, column: index)
        }
        if let anchor = remap(selection.anchor), let active = remap(selection.active) {
            table.selectGridRange(anchor: anchor, active: active)
        } else if !rows.isEmpty {
            table.selectRowIndexes(rows, byExtendingSelection: false)
        }
        table.headerView?.needsLayout = true
        table.needsDisplay = true
        WorkspaceDatabaseDataRowView.invalidateVisibleRows(in: table)
        return true
    }
}
