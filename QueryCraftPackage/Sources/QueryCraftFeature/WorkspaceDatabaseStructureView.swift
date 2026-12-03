import SwiftUI

struct WorkspaceDatabaseStructureView: View {
    let columns: [WorkspaceDatabaseSchemaEditorState.ColumnItem]
    let descriptor: WorkspaceDatabaseSchemaEditingDescriptor
    let schemaChoices: WorkspaceDatabaseSchemaChoices
    @Binding var selection: UUID?
    let isEditable: Bool
    let add: @MainActor () -> Void
    let duplicate: @MainActor (UUID) -> Void
    let update: @MainActor (
        UUID,
        WorkspaceDatabaseSchemaEditorState.ColumnDefinition
    ) -> Void
    let primaryKeyColumnIDs: Set<UUID>
    let setPrimaryKey: @MainActor (UUID, Bool) -> Void
    let delete: @MainActor (UUID) -> Void
    let searchController: WorkspaceGridSearchController

    @State private var preferences = ApplicationPreferences.shared

    var body: some View {
        VStack(spacing: 0) {
            if columns.isEmpty {
                ContentUnavailableView(
                    AppCopy.current.text("没有字段", "No Columns"),
                    systemImage: "rectangle.split.3x1"
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                if searchController.isPresented {
                    WorkspaceGridSearchBar(
                        controller: searchController,
                        placeholder: AppCopy.current.text("在结构中查找", "Find in Structure")
                    )
                }

                WorkspaceDatabaseSchemaGrid(
                    content: .columns(columns),
                    descriptor: descriptor,
                    schemaChoices: schemaChoices,
                    availableColumnNames: columns
                        .filter { !$0.isDeleted }
                        .map(\.definition.name)
                        .filter { !$0.isEmpty },
                    selection: $selection,
                    isEditable: isEditable,
                    usesAlternatingRows: preferences.usesAlternatingTableRows,
                    accessibilityIdentifier: "databaseObjectStructure",
                    add: add,
                    duplicate: duplicate,
                    updateColumn: update,
                    updateIndex: { _, _ in },
                    primaryKeyColumnIDs: primaryKeyColumnIDs,
                    setPrimaryKey: setPrimaryKey,
                    delete: delete,
                    searchController: searchController
                )
            }
        }
        .workspaceFocusedValue(
            \.workspaceGridSearchActions,
            columns.isEmpty ? nil : WorkspaceGridSearchCommandActions(search: searchController.present)
        )
        .accessibilityIdentifier("databaseObjectStructure")
    }
}
