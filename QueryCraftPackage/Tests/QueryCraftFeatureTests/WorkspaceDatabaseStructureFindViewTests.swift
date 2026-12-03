import AppKit
import SwiftUI
import Testing
@testable import QueryCraftFeature

@MainActor
struct WorkspaceDatabaseStructureFindViewTests {
    @Test
    func findOpensTheFieldAndReturnRevealsTheNextCellWithoutTakingFocus() async throws {
        let columns = (0..<100).map { row in
            WorkspaceDatabaseSchemaEditorState.ColumnItem(column: WorkspaceDatabaseColumn(
                name: row == 3 ? "owner_id" : "field_\(row)", type: "int", collation: nil,
                isNullable: false, key: "", defaultValue: nil, extra: "",
                comment: row == 90 ? "record owner" : ""
            ))
        }
        var selectedID: UUID?
        let search = WorkspaceGridSearchController()
        let host = NSHostingView(rootView: WorkspaceDatabaseStructureView(
            columns: columns, descriptor: .unavailable, schemaChoices: .empty,
            selection: Binding(get: { selectedID }, set: { selectedID = $0 }),
            isEditable: false, add: {}, duplicate: { _ in }, update: { _, _ in },
            primaryKeyColumnIDs: [], setPrimaryKey: { _, _ in }, delete: { _ in },
            searchController: search
        ))
        host.frame = NSRect(x: 0, y: 0, width: 900, height: 240)
        let window = NSWindow(contentRect: host.frame,
                              styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        host.sizingOptions = []
        window.contentView = host
        defer {
            window.makeFirstResponder(nil)
            window.close()
        }

        try await wait(in: host) { WorkspaceDirectDrawTableView.visibleSearchTarget(in: window) != nil }
        let table = try #require(WorkspaceDirectDrawTableView.visibleSearchTarget(in: window))
        #expect(window.makeFirstResponder(table))
        #expect(table.tryToPerform(#selector(WorkspaceDirectDrawTableView.findInData(_:)), with: nil))
        try await wait(in: host) {
            guard let editor = window.firstResponder as? NSTextView,
                  let field = editor.delegate as? NSSearchField else { return false }
            return field.accessibilityIdentifier() == "gridSearchField"
        }
        let editor = try #require(window.firstResponder as? NSTextView)
        let field = try #require(editor.delegate as? NSSearchField)
        let delegate = try #require(field.delegate as? WorkspaceGridSearchField.Coordinator)
        #expect(field.placeholderString == AppCopy.current.text("在结构中查找", "Find in Structure"))

        field.stringValue = "owner"
        delegate.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
        try await wait(in: host) { !search.isSearching && search.matches.count == 2 }
        #expect(selectedID == columns[3].id)
        #expect(window.firstResponder === editor)

        #expect(delegate.control(field, textView: editor, doCommandBy: #selector(NSResponder.insertNewline(_:))))
        let comment = table.column(withIdentifier: NSUserInterfaceItemIdentifier("databaseSchema.comment"))
        #expect(table.gridSelection.active == WorkspaceGridCoordinate(row: 90, column: comment))
        #expect(selectedID == columns[90].id)
        #expect(table.visibleRect.intersects(table.frameOfCell(atColumn: comment, row: 90)))
        #expect(window.firstResponder === editor)
    }

    private func wait(in host: NSView, until condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition() && ContinuousClock.now < deadline {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(condition())
    }
}
