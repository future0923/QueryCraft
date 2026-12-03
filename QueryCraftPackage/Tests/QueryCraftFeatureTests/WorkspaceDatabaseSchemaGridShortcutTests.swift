import AppKit
import SwiftUI
import Testing

@testable import QueryCraftFeature

@MainActor
struct WorkspaceDatabaseSchemaGridShortcutTests {
    @Test
    func commandLettersUsePhysicalKeysForPublishedSchemaActions() async throws {
        let selectedID = UUID()
        var addCount = 0
        var duplicatedIDs: [UUID] = []
        let actions = WorkspaceDatabaseSchemaRowCommandActions(
            kind: .column,
            selectedID: selectedID,
            canAdd: true,
            canDuplicate: true,
            canDelete: true,
            add: { addCount += 1 },
            duplicate: { duplicatedIDs.append($0) },
            delete: { _ in }
        )
        let coordinator = WorkspaceDatabaseDataRowKeyCommandHandler.Coordinator(
            actions: nil,
            filterPresentationActions: nil,
            objectDetailTabActions: nil,
            isSuspended: false,
            schemaActions: actions
        )
        let addEvent = try #require(
            NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: .command,
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                characters: "中",
                charactersIgnoringModifiers: "中",
                isARepeat: false,
                keyCode: 34
            )
        )
        let duplicateEvent = try #require(
            NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: .command,
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                characters: "文",
                charactersIgnoringModifiers: "文",
                isARepeat: false,
                keyCode: 2
            )
        )

        #expect(coordinator.handle(addEvent))
        #expect(coordinator.handle(duplicateEvent))
        await withCheckedContinuation { continuation in
            RunLoop.main.perform {
                continuation.resume()
            }
        }
        #expect(addCount == 1)
        #expect(duplicatedIDs == [selectedID])
    }

    @Test
    func commandIAddsColumnWhileSchemaGridIsFirstResponder() throws {
        var addCount = 0
        var selection: UUID?
        let coordinator = WorkspaceDatabaseSchemaGridCoordinator(
            content: .columns([]),
            descriptor: .schemaGridTest,
            schemaChoices: .empty,
            availableColumnNames: [],
            selection: Binding(
                get: { selection },
                set: { selection = $0 }
            ),
            isEditable: true,
            usesAlternatingRows: true,
            accessibilityIdentifier: "testSchemaGrid",
            add: { addCount += 1 },
            duplicate: { _ in },
            updateColumn: { _, _ in },
            updateIndex: { _, _ in },
            primaryKeyColumnIDs: [],
            setPrimaryKey: { _, _ in },
            delete: { _ in }
        )
        let tableView = try #require(
            coordinator.makeScrollView().documentView
                as? WorkspaceDirectDrawTableView
        )
        let event = try #require(
            NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: .command,
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                characters: "中",
                charactersIgnoringModifiers: "中",
                isARepeat: false,
                keyCode: 34
            )
        )

        #expect(
            coordinator.handleKeyCommand(
                event,
                firstResponder: tableView
            )
        )
        #expect(addCount == 1)
        coordinator.stopKeyCommandMonitoring()
    }

    @Test
    func primaryKeyChangeRefreshesOnlyTheAffectedVisibleRow() throws {
        let items = ["id", "name"].map { name in
            WorkspaceDatabaseSchemaEditorState.ColumnItem(
                column: WorkspaceDatabaseColumn(
                    name: name,
                    type: "int",
                    collation: nil,
                    isNullable: false,
                    key: "",
                    defaultValue: nil,
                    extra: "",
                    comment: ""
                )
            )
        }
        var selection: UUID?
        let coordinator = WorkspaceDatabaseSchemaGridCoordinator(
            content: .columns(items),
            descriptor: .schemaGridTest,
            schemaChoices: .empty,
            availableColumnNames: [],
            selection: Binding(
                get: { selection },
                set: { selection = $0 }
            ),
            isEditable: true,
            usesAlternatingRows: true,
            accessibilityIdentifier: "testSchemaGrid",
            add: {},
            duplicate: { _ in },
            updateColumn: { _, _ in },
            updateIndex: { _, _ in },
            primaryKeyColumnIDs: [],
            setPrimaryKey: { _, _ in },
            delete: { _ in }
        )
        let scrollView = coordinator.makeScrollView()
        let tableView = try #require(
            scrollView.documentView as? WorkspaceDirectDrawTableView
        )
        scrollView.frame = NSRect(x: 0, y: 0, width: 960, height: 240)
        scrollView.layoutSubtreeIfNeeded()
        let firstRow = try #require(
            tableView.rowView(atRow: 0, makeIfNecessary: true)
                as? WorkspaceDatabaseSchemaRowView
        )
        let secondRow = try #require(
            tableView.rowView(atRow: 1, makeIfNecessary: true)
                as? WorkspaceDatabaseSchemaRowView
        )
        #expect(firstRow.booleanValue(at: 4) == false)
        #expect(secondRow.booleanValue(at: 4) == false)

        coordinator.update(
            content: .columns(items),
            descriptor: .schemaGridTest,
            schemaChoices: .empty,
            availableColumnNames: [],
            selection: Binding(
                get: { selection },
                set: { selection = $0 }
            ),
            isEditable: true,
            usesAlternatingRows: true,
            accessibilityIdentifier: "testSchemaGrid",
            add: {},
            duplicate: { _ in },
            updateColumn: { _, _ in },
            updateIndex: { _, _ in },
            primaryKeyColumnIDs: [items[0].id],
            setPrimaryKey: { _, _ in },
            delete: { _ in }
        )

        #expect(
            tableView.rowView(atRow: 0, makeIfNecessary: false) === firstRow
        )
        #expect(
            tableView.rowView(atRow: 1, makeIfNecessary: false) === secondRow
        )
        #expect(firstRow.booleanValue(at: 4) == true)
        #expect(secondRow.booleanValue(at: 4) == false)
        coordinator.stopKeyCommandMonitoring()
    }

    @Test
    func restoringEditabilityReconfiguresVisibleIndexRowsInPlace() throws {
        let item = WorkspaceDatabaseSchemaEditorState.IndexItem(
            index: WorkspaceDatabaseIndex(
                name: "users_name_idx",
                columns: [
                    WorkspaceDatabaseIndexColumn(
                        sequence: 1,
                        name: "name",
                        prefixLength: nil,
                        direction: "A",
                        isExpression: false
                    ),
                ],
                isUnique: false,
                type: "BTREE",
                cardinality: nil,
                isVisible: true,
                comment: ""
            )
        )
        var selection: UUID?
        let coordinator = WorkspaceDatabaseSchemaGridCoordinator(
            content: .indexes([item]),
            descriptor: .schemaGridTest,
            schemaChoices: .empty,
            availableColumnNames: ["name"],
            selection: Binding(
                get: { selection },
                set: { selection = $0 }
            ),
            isEditable: false,
            usesAlternatingRows: true,
            accessibilityIdentifier: "testSchemaGrid",
            add: {},
            duplicate: { _ in },
            updateColumn: { _, _ in },
            updateIndex: { _, _ in },
            primaryKeyColumnIDs: [],
            setPrimaryKey: { _, _ in },
            delete: { _ in }
        )
        let scrollView = coordinator.makeScrollView()
        let tableView = try #require(
            scrollView.documentView as? WorkspaceDirectDrawTableView
        )
        scrollView.frame = NSRect(x: 0, y: 0, width: 960, height: 240)
        scrollView.layoutSubtreeIfNeeded()
        let rowView = try #require(
            tableView.rowView(atRow: 0, makeIfNecessary: true)
                as? WorkspaceDatabaseSchemaRowView
        )
        #expect(!rowView.isEditable(at: 3))

        coordinator.update(
            content: .indexes([item]),
            descriptor: .schemaGridTest,
            schemaChoices: .empty,
            availableColumnNames: ["name"],
            selection: Binding(
                get: { selection },
                set: { selection = $0 }
            ),
            isEditable: true,
            usesAlternatingRows: true,
            accessibilityIdentifier: "testSchemaGrid",
            add: {},
            duplicate: { _ in },
            updateColumn: { _, _ in },
            updateIndex: { _, _ in },
            primaryKeyColumnIDs: [],
            setPrimaryKey: { _, _ in },
            delete: { _ in }
        )

        #expect(
            tableView.rowView(atRow: 0, makeIfNecessary: false) === rowView
        )
        #expect(rowView.isEditable(at: 3))
        coordinator.stopKeyCommandMonitoring()
    }

    @Test(arguments: [
        WorkspaceDatabaseSchemaEditingDescriptor.schemaGridTest,
        .schemaGridPostgreSQL, .unavailable,
    ])
    func structureFindRevealsCellsInTheCurrentTable(
        descriptor: WorkspaceDatabaseSchemaEditingDescriptor
    ) async throws {
        typealias Item = WorkspaceDatabaseSchemaEditorState.ColumnItem
        func item(_ name: String, comment: String = "") -> Item {
            Item(column: WorkspaceDatabaseColumn(name: name, type: "int", collation: nil,
                isNullable: false, key: "", defaultValue: nil, extra: "", comment: comment))
        }
        var columns = (0..<100).map { item("field_\($0)") }
        columns[1] = item("owner_id")
        columns[98] = item("agent_id", comment: "负责人 OWNER")
        var selectedID: UUID?
        let selection = Binding(get: { selectedID }, set: { selectedID = $0 })
        let search = WorkspaceGridSearchController()
        let coordinator = WorkspaceDatabaseSchemaGridCoordinator(
            content: .columns(columns), descriptor: descriptor, schemaChoices: .empty,
            availableColumnNames: [], selection: selection, isEditable: descriptor.canEdit,
            usesAlternatingRows: true, accessibilityIdentifier: "structureFind",
            add: {}, duplicate: { _ in }, updateColumn: { _, _ in }, updateIndex: { _, _ in },
            primaryKeyColumnIDs: [], setPrimaryKey: { _, _ in }, delete: { _ in },
            searchController: search
        )
        let scroll = coordinator.makeScrollView()
        defer { coordinator.stopKeyCommandMonitoring() }
        let table = try #require(scroll.documentView as? WorkspaceDirectDrawTableView)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 180),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = scroll
        defer { window.contentView = nil }
        scroll.layoutSubtreeIfNeeded()
        func column(_ identifier: String) -> Int {
            table.column(withIdentifier: NSUserInterfaceItemIdentifier("databaseSchema." + identifier))
        }
        try #require(column("comment") > 1)
        table.moveColumn(column("comment"), toColumn: 1)
        table.moveColumn(column("name"), toColumn: table.numberOfColumns - 1)
        if !descriptor.canEdit {
            #expect(table.numberOfColumns == 5) // Includes the leading status column.
            #expect(table.canEditCellHandler?(1, column("name")) == false)
        }
        func expectHit(row: Int, field: String, id: UUID) {
            let index = column(field)
            #expect(table.gridSelection.active == WorkspaceGridCoordinate(row: row, column: index))
            #expect(selectedID == id)
            #expect(scroll.documentVisibleRect.intersects(table.frameOfCell(atColumn: index, row: row)))
        }

        table.findInData(nil)
        #expect(search.isPresented)
        search.query = "owner"
        try await waitForSearch(search)
        #expect(search.matches.count == 2)
        expectHit(row: 1, field: "name", id: columns[1].id)
        search.selectNextMatch()
        expectHit(row: 98, field: "comment", id: columns[98].id)
        search.selectNextMatch()
        expectHit(row: 1, field: "name", id: columns[1].id)
        search.selectPreviousMatch()
        expectHit(row: 98, field: "comment", id: columns[98].id)

        search.query = "不存在的字段"
        try await waitForSearch(search)
        #expect(search.matches.isEmpty)
        #expect(table.numberOfRows == columns.count)
        let direct = WorkspaceGridCoordinate(row: 17, column: column("name"))
        table.selectGridRange(anchor: direct, active: direct)
        search.selectNextMatch()
        #expect(selectedID == columns[17].id)
        #expect(table.gridSelection.active == direct)

        // Replace the object before the old query has finished debouncing.
        search.query = "负责人"
        let replacement = [item("replacement_id", comment: "负责人")]
        coordinator.update(content: .columns(replacement), descriptor: descriptor, schemaChoices: .empty,
            availableColumnNames: [], selection: selection, isEditable: descriptor.canEdit,
            usesAlternatingRows: true, accessibilityIdentifier: "structureFind", add: {},
            duplicate: { _ in }, updateColumn: { _, _ in }, updateIndex: { _, _ in },
            primaryKeyColumnIDs: [], setPrimaryKey: { _, _ in }, delete: { _ in })
        try await waitForSearch(search)
        #expect(search.matches.count == 1)
        expectHit(row: 0, field: "comment", id: replacement[0].id)
    }

    private func waitForSearch(_ search: WorkspaceGridSearchController) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while search.isSearching && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(!search.isSearching)
    }
}

private extension WorkspaceDatabaseSchemaEditingDescriptor {
    static let schemaGridTest = schemaGridDescriptor(
        columnFields: ColumnField.allCases, automaticValueStyle: .autoIncrement
    )
    static let schemaGridPostgreSQL = schemaGridDescriptor(
        columnFields: [.name, .type, .primaryKey, .nullable, .defaultValue, .automaticValue,
                       .generatedStorage, .generationExpression, .comment],
        automaticValueStyle: .identity
    )

    private static func schemaGridDescriptor(
        columnFields: [ColumnField], automaticValueStyle: AutomaticValueStyle
    ) -> Self {
        Self(
            columnFields: columnFields,
            indexFields: IndexField.allCases,
            defaultColumnType: "VARCHAR(255)",
            columnTypes: ["INT", "VARCHAR(255)"],
            indexKinds: WorkspaceDatabaseSchemaEditorState.IndexKind.allCases,
            indexMethods: ["BTREE", "HASH"],
            generatedStorages: WorkspaceDatabaseSchemaEditorState.GeneratedStorage
                .allCases,
            automaticValueStyle: automaticValueStyle,
            supportsTableOptions: true,
            supportsColumnVisibility: true,
            supportsOnUpdateExpression: true,
            supportsAlteringGeneratedColumns: true,
            supportsIndexPrefixLength: true,
            supportsIndexDirection: true
        )
    }
}
