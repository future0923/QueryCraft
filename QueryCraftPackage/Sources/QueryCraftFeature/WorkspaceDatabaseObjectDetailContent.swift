import SwiftUI

struct WorkspaceDatabaseObjectDetailContent: View {
    var highlightContext: SQLHighlightContext = .generic
    let detailsState: WorkspaceDatabaseObjectDetailsState
    let indexesState: WorkspaceDatabaseIndexesState
    let dataState: WorkspaceDatabaseDataState
    let availableTabs: [WorkspaceDatabaseObjectDetailTab]
    let selectedTab: WorkspaceDatabaseObjectDetailTab
    let retry: () -> Void
    let sortData: (WorkspaceDatabaseDataSort) -> Void
    var sortCurrentPage: ((WorkspaceDatabaseDataSort) -> Void)? = nil
    var supportsDatabaseSorting = true
    let appliedDataFilter: WorkspaceDatabaseDataFilter
    let dataFilterEditor: WorkspaceDatabaseDataFilterEditor
    let isDataFilterPresented: Bool
    let detailsStateForDataFilter: WorkspaceDatabaseObjectDetailsState
    let editDataFilter: () -> Void
    let clearDataFilter: () -> Void
    let closeDataFilter: @MainActor @Sendable () -> Void
    let applyDataFilter: () -> Void
    let retryDataFilterDetails: () -> Void
    let exportAllRowsProvider: WorkspaceDataExportAllRowsProvider?
    let exportFileName: String
    let exportController: WorkspaceDataExportController
    let searchController: WorkspaceGridSearchController
    let structureSearchController: WorkspaceGridSearchController
    let prepareCellEdit: ((WorkspaceDatabaseDataCellEditTarget) ->
        WorkspaceDatabaseDataCellInlineEditContext?)?
    let prepareCellEditAsync: ((WorkspaceDatabaseDataCellEditTarget) async ->
        WorkspaceDatabaseDataCellInlineEditContext?)?
    let updateCellEdit: @MainActor (
        WorkspaceDatabaseDataCellInlineEditContext,
        WorkspaceDatabaseInspectorMutation
    ) -> Void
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
    let selectedDataRowIndexes: IndexSet
    let rowActionKind: WorkspaceDatabaseDataRowActionKind
    let addRow: (@MainActor () -> Void)?
    let duplicateRow: (@MainActor (Int) -> Void)?
    let deleteRows: (@MainActor (IndexSet) -> Void)?
    let pasteRows: WorkspaceGridPasteRowsAction?
    let selectRowsForActions: @MainActor (IndexSet) -> Void
    var kafkaCopyAction: WorkspaceKafkaMessageCopyAction? = nil
    var columnVisibility: WorkspaceGridColumnVisibility? = nil
    var sqlHeaderScope: String? = nil
    let canEditSchema: Bool
    let schemaEditingDescriptor: WorkspaceDatabaseSchemaEditingDescriptor
    let schemaEditor: WorkspaceDatabaseSchemaEditorState
    @Binding var tableOptions: WorkspaceDatabaseTableOptions
    @Binding var selectedSchemaColumnID: UUID?
    @Binding var selectedSchemaIndexID: UUID?
    let addSchemaColumn: @MainActor () -> Void
    let duplicateSchemaColumn: @MainActor (UUID) -> Void
    let updateSchemaColumn: @MainActor (
        UUID,
        WorkspaceDatabaseSchemaEditorState.ColumnDefinition
    ) -> Void
    let setSchemaColumnPrimaryKey: @MainActor (UUID, Bool) -> Void
    let deleteSchemaColumn: @MainActor (UUID) -> Void
    let addSchemaIndex: @MainActor () -> Void
    let duplicateSchemaIndex: @MainActor (UUID) -> Void
    let updateSchemaIndex: @MainActor (
        UUID,
        WorkspaceDatabaseSchemaEditorState.IndexDefinition
    ) -> Void
    let deleteSchemaIndex: @MainActor (UUID) -> Void

    var body: some View {
        WorkspaceDatabaseObjectDetailTabHost(
                highlightContext: highlightContext,
            availableTabs: availableTabs,
            selectedTab: selectedTab,
            detailsState: detailsState,
            indexesState: indexesState,
            dataState: dataState,
            retry: retry,
            sortData: sortData,
            sortCurrentPage: sortCurrentPage,
            supportsDatabaseSorting: supportsDatabaseSorting,
            appliedDataFilter: appliedDataFilter,
            dataFilterEditor: dataFilterEditor,
            isDataFilterPresented: isDataFilterPresented,
            detailsStateForDataFilter: detailsStateForDataFilter,
            editDataFilter: editDataFilter,
            clearDataFilter: clearDataFilter,
            closeDataFilter: closeDataFilter,
            applyDataFilter: applyDataFilter,
            retryDataFilterDetails: retryDataFilterDetails,
            exportAllRowsProvider: exportAllRowsProvider,
            exportFileName: exportFileName,
            exportController: exportController,
            searchController: searchController,
            structureSearchController: structureSearchController,
            prepareCellEdit: prepareCellEdit,
            prepareCellEditAsync: prepareCellEditAsync,
            updateCellEdit: updateCellEdit,
            pendingLoadedUpdates: pendingLoadedUpdates,
            rowInsertEditor: rowInsertEditor,
            updateRowInsertDraft: updateRowInsertDraft,
            submitRowInsert: submitRowInsert,
            cancelRowInsert: cancelRowInsert,
            pendingDeleteRowIndexes: pendingDeleteRowIndexes,
            selectedDataRowIndexes: selectedDataRowIndexes,
            rowActionKind: rowActionKind,
            addRow: addRow,
            duplicateRow: duplicateRow,
            deleteRows: deleteRows,
            pasteRows: pasteRows,
            selectRowsForActions: selectRowsForActions,
            kafkaCopyAction: kafkaCopyAction,
            columnVisibility: columnVisibility,
            sqlHeaderScope: sqlHeaderScope,
            canEditSchema: canEditSchema,
            schemaEditingDescriptor: schemaEditingDescriptor,
            schemaEditor: schemaEditor,
            tableOptions: $tableOptions,
            selectedSchemaColumnID: $selectedSchemaColumnID,
            selectedSchemaIndexID: $selectedSchemaIndexID,
            addSchemaColumn: addSchemaColumn,
            duplicateSchemaColumn: duplicateSchemaColumn,
            updateSchemaColumn: updateSchemaColumn,
            setSchemaColumnPrimaryKey: setSchemaColumnPrimaryKey,
            deleteSchemaColumn: deleteSchemaColumn,
            addSchemaIndex: addSchemaIndex,
            duplicateSchemaIndex: duplicateSchemaIndex,
            updateSchemaIndex: updateSchemaIndex,
            deleteSchemaIndex: deleteSchemaIndex
        )
    }
}
