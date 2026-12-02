import AppKit
import SwiftUI

struct WorkspaceDatabaseDataTable: NSViewRepresentable {
    var columnVisibility: WorkspaceGridColumnVisibility? = nil
    let page: WorkspaceDatabaseDataPage
    let isFetching: Bool
    let usesAlternatingRows: Bool
    let nullDisplayText: String
    let emptyStringDisplayText: String
    let copyIncludesColumnNames: Bool
    var formatsTimestamps: Bool = true
    var sqlHeaderConfiguration: WorkspaceSQLGridHeaderConfiguration? = nil
    let cellFont: NSFont
    let exportController: WorkspaceDataExportController
    let searchController: WorkspaceGridSearchController
    let exportAllRowsProvider: WorkspaceDataExportAllRowsProvider?
    let exportFileName: String
    let sortData: (WorkspaceDatabaseDataSort) -> Void
    var sortCurrentPage: ((WorkspaceDatabaseDataSort) -> Void)? = nil
    var supportsDatabaseSorting = true
    let prepareCellEdit: ((WorkspaceDatabaseDataCellEditTarget) ->
        WorkspaceDatabaseDataCellInlineEditContext?)?
    let prepareCellEditAsync: ((WorkspaceDatabaseDataCellEditTarget) async ->
        WorkspaceDatabaseDataCellInlineEditContext?)?
    let updateCellEdit: @MainActor (
        WorkspaceDatabaseDataCellInlineEditContext,
        WorkspaceDatabaseInspectorMutation
    ) -> Void
    let databaseColumns: [WorkspaceDatabaseColumn]
    let pendingLoadedUpdates: [WorkspaceDatabaseInspectorPendingUpdate]
    let rowInsertEditor: WorkspaceDatabaseDataRowInsertEditorState
    let updateRowInsertDraft: @MainActor (
        UUID,
        String,
        WorkspaceDatabaseDataRowInsertDraft
    ) -> Void
    let submitRowInsert: @MainActor () -> Void
    let cancelRowInsert: @MainActor () -> Void
    let pendingDeleteRowIndexes: IndexSet
    let selectedRowIndexes: IndexSet
    let rowActionKind: WorkspaceDatabaseDataRowActionKind
    let addRow: (@MainActor () -> Void)?
    let duplicateRow: (@MainActor (Int) -> Void)?
    let deleteRows: (@MainActor (IndexSet) -> Void)?
    let pasteRows: WorkspaceGridPasteRowsAction?
    let selectRowsForActions: @MainActor (IndexSet) -> Void
    var kafkaCopyAction: WorkspaceKafkaMessageCopyAction? = nil
    var mappingActions: WorkspaceMappingGridActions? = nil

    func makeCoordinator() -> WorkspaceDatabaseDataTableCoordinator {
        WorkspaceDatabaseDataTableCoordinator(
            page: page,
            isFetching: isFetching,
            usesAlternatingRows: usesAlternatingRows,
            nullDisplayText: nullDisplayText,
            emptyStringDisplayText: emptyStringDisplayText,
            copyIncludesColumnNames: copyIncludesColumnNames,
            formatsTimestamps: formatsTimestamps,
            sqlHeaderConfiguration: sqlHeaderConfiguration,
            cellFont: cellFont,
            exportController: exportController,
            searchController: searchController,
            exportAllRowsProvider: exportAllRowsProvider,
            exportFileName: exportFileName,
            sortData: sortData,
            sortCurrentPage: sortCurrentPage,
            supportsDatabaseSorting: supportsDatabaseSorting,
            prepareCellEdit: prepareCellEdit,
            prepareCellEditAsync: prepareCellEditAsync,
            updateCellEdit: updateCellEdit,
            databaseColumns: databaseColumns,
            pendingLoadedUpdates: pendingLoadedUpdates,
            rowInsertEditor: rowInsertEditor,
            updateRowInsertDraft: updateRowInsertDraft,
            submitRowInsert: submitRowInsert,
            cancelRowInsert: cancelRowInsert,
            pendingDeleteRowIndexes: pendingDeleteRowIndexes,
            selectedRowIndexes: selectedRowIndexes,
            rowActionKind: rowActionKind,
            addRow: addRow,
            duplicateRow: duplicateRow,
            deleteRows: deleteRows,
            pasteRows: pasteRows,
            selectRowsForActions: selectRowsForActions
        )
    }

    func makeNSView(
        context: Context
    ) -> NSScrollView {
        context.coordinator.mappingActions = mappingActions
        context.coordinator.kafkaCopyAction = kafkaCopyAction
        let scrollView = context.coordinator.makeScrollView()
        context.coordinator.applyColumnVisibility(columnVisibility)
        return scrollView
    }

    func updateNSView(
        _ scrollView: NSScrollView,
        context: Context
    ) {
        context.coordinator.mappingActions = mappingActions
        context.coordinator.kafkaCopyAction = kafkaCopyAction
        context.coordinator.update(
            page: page,
            isFetching: isFetching,
            usesAlternatingRows: usesAlternatingRows,
            nullDisplayText: nullDisplayText,
            emptyStringDisplayText: emptyStringDisplayText,
            copyIncludesColumnNames: copyIncludesColumnNames,
            formatsTimestamps: formatsTimestamps,
            sqlHeaderConfiguration: sqlHeaderConfiguration,
            cellFont: cellFont,
            exportAllRowsProvider: exportAllRowsProvider,
            exportFileName: exportFileName,
            sortData: sortData,
            sortCurrentPage: sortCurrentPage,
            supportsDatabaseSorting: supportsDatabaseSorting,
            prepareCellEdit: prepareCellEdit,
            prepareCellEditAsync: prepareCellEditAsync,
            updateCellEdit: updateCellEdit,
            databaseColumns: databaseColumns,
            pendingLoadedUpdates: pendingLoadedUpdates,
            rowInsertEditor: rowInsertEditor,
            updateRowInsertDraft: updateRowInsertDraft,
            submitRowInsert: submitRowInsert,
            cancelRowInsert: cancelRowInsert,
            pendingDeleteRowIndexes: pendingDeleteRowIndexes,
            selectedRowIndexes: selectedRowIndexes,
            rowActionKind: rowActionKind,
            addRow: addRow,
            duplicateRow: duplicateRow,
            deleteRows: deleteRows,
            pasteRows: pasteRows,
            selectRowsForActions: selectRowsForActions
        )
        context.coordinator.applyColumnVisibility(columnVisibility)
    }
}
