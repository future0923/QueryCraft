import AppKit
import Testing
@testable import QueryCraftFeature

@MainActor
struct WorkspaceGridColumnVisibilityTests {
    @Test func queryAndTableUseVisibleCoordinatesWhileExportKeepsAllColumns() async throws {
        let names = ["id", "id", "name"]
        let columns = names.enumerated().map { WorkspaceDatabaseDataColumn(id: $0.offset, name: $0.element) }
        let row = WorkspaceDatabaseDataRow(id: 0, values: [.text("left"), .text("hidden"), .text("right")])
        let store = try WorkspaceQueryResultStore(temporary: false)
        try await store.append([row])
        let query = WorkspaceQueryResultTableCoordinator(page: .init(columns: columns, store: store, rowCount: 1))
        let page = WorkspaceDatabaseDataPage(columns: columns, rows: [row], offset: 0, limit: 50, hasNextPage: false)
        let data = WorkspaceDatabaseDataTableCoordinator(page: page, isFetching: false, sortData: { _ in })
        for isQuery in [true, false] {
            let scroll = isQuery ? query.makeScrollView() : data.makeScrollView()
            let table = try #require(scroll.documentView as? WorkspaceDirectDrawTableView)
            let apply = isQuery ? query.applyColumnVisibility : data.applyColumnVisibility
            let visibility = WorkspaceGridColumnVisibility(scope: .result(["select"], columns), names: names,
                                                          preferences: WorkspaceGridColumnPreferences())
            let middle = table.tableColumns[2]
            middle.width = 211
            apply(visibility)
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 260),
                                  styleMask: .borderless, backing: .buffered, defer: false)
            window.contentView = scroll
            scroll.layoutSubtreeIfNeeded()
            let header = try #require(table.headerView)
            func menu(at index: Int) throws -> NSMenu {
                let rect = header.headerRect(ofColumn: index)
                let point = header.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
                let event = try #require(NSEvent.mouseEvent(with: .rightMouseDown, location: point, modifierFlags: [],
                                                            timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                                            eventNumber: 0, clickCount: 1, pressure: 1))
                return try #require(header.menu(for: event))
            }
            let headerMenu = try menu(at: 2)
            let hide = try #require(headerMenu.items.firstIndex { $0.title.contains("id (#2)") })
            headerMenu.performActionForItem(at: hide)
            apply(visibility.current)
            #expect(table.tableColumns.map(\.title) == ["", "id", "name"])
            table.selectGridRange(anchor: .init(row: 0, column: 1), active: .init(row: 0, column: 2))
            let snapshot = try #require(table.dataExportSnapshot())
            #expect(snapshot.allColumns.map(\.dataIndex) == [0, 1, 2])
            #expect(snapshot.selectedColumns?.map(\.dataIndex) == [0, 2])
            #expect(snapshot.rowAt(0)?.values == row.values)
            #expect(table.gridSearchController?.searchableColumnIndexes == [0, 2])
            let result = try await WorkspaceGridSearchWorker().search(source: .tablePage(page),
                request: .init(query: "hidden", dataColumnIndex: nil, searchOperator: .equals,
                               isCaseSensitive: false, hiddenColumns: visibility.current.hidden))
            #expect(result.matches.isEmpty)
            let restoreMenu = try #require(try menu(at: 1).items.compactMap(\.submenu).first { submenu in
                submenu.items.contains { $0.title == "id (#2)" }
            })
            restoreMenu.performActionForItem(at: restoreMenu.indexOfItem(withTitle: "id (#2)"))
            apply(visibility.current)
            #expect(table.tableColumns[2] === middle)
            #expect(middle.width == 211)
        }
    }

    @Test func persistenceIsObjectScopedAndAlwaysLeavesOneColumn() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        func layout(_ profile: String, _ names: [String]) -> WorkspaceGridColumnVisibility {
            .init(scope: .table([profile, "db", "public", "users"]), names: names,
                  preferences: WorkspaceGridColumnPreferences(defaults: defaults))
        }
        let names = ["id", "updated_at", "name"]
        layout("A", names).hide(1)
        #expect(layout("A", ["name", "id", "updated_at"]).hidden == IndexSet(integer: 2))
        #expect(layout("B", names).hidden.isEmpty)
        let only = layout("A", ["updated_at"])
        only.hide(0)
        #expect(only.current.hidden.isEmpty)
    }

    @Test func mobileTableIdentifiersPersistWithoutCollidingAtTheirSeparator() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        func layout(_ table: String) -> WorkspaceGridColumnVisibility {
            .init(scope: .table(["profile", "db\0public\0" + table]), names: ["id", "memo", "tag"],
                  preferences: WorkspaceGridColumnPreferences(defaults: defaults))
        }
        layout("item").hide(1)
        layout("sale").hide(2)
        #expect(layout("item").hidden == IndexSet(integer: 1))
        #expect(layout("sale").hidden == IndexSet(integer: 2))
        #expect(defaults.persistentDomain(forName: suite)?.keys.allSatisfy { !$0.utf8.contains(0) } == true)
    }
}
