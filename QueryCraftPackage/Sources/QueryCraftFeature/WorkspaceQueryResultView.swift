import SwiftUI

struct WorkspaceQueryResultView: View {
    let state: WorkspaceQueryExecutionState
    let statementResults: [WorkspaceStatementResult]
    @Binding var selectedStatementResultIndex: Int
    let elapsedSeconds: Double
    let currentDatabase: String?
    let databaseType: DatabaseType
    var highlightContext: SQLHighlightContext = .generic
    let supportsDataEditing: Bool
    let safetyLock: WorkspaceSafetyLock
    let contentID: WorkspaceContentTabID
    let pendingChangesRegistry: WorkspacePendingChangesRegistry
    let fetchDetails: @MainActor (WorkspaceDatabaseObjectSelection) async throws
        -> WorkspaceDatabaseObjectDetails
    let applyChanges: @MainActor (WorkspaceDatabaseDataChangeSet) async throws
        -> Void
    let dismiss: () -> Void
    let updateInspectorContext:
        @MainActor (WorkspaceQueryResultInspectorContext) -> Void
    var resultSchema: String? = nil
    var documentColumnPreferences: WorkspaceGridColumnPreferences? = nil
    @State private var localColumnPreferences = WorkspaceGridColumnPreferences()
    private var columnPreferences: WorkspaceGridColumnPreferences { documentColumnPreferences ?? localColumnPreferences }
    @State private var preferences = ApplicationPreferences.shared
    @State private var exportController = WorkspaceDataExportController()
    @State private var searchController = WorkspaceGridSearchController()
    @State private var pendingCellUpdates: [WorkspaceQueryResultPendingCellUpdate] = []
    @State private var pendingRowDeletes: [WorkspaceQueryResultPendingDelete] = []
    @State private var rowInsertEditor = WorkspaceDatabaseDataRowInsertEditorState()
    @State private var insertSheet: WorkspaceQueryResultInsertDraft?
    @State private var insertSelections: [UUID: WorkspaceDatabaseObjectSelection] = [:]
    @State private var insertFeedback: String?
    @State private var detailsBySelection: [
        WorkspaceDatabaseObjectSelection: WorkspaceDatabaseObjectDetails
    ] = [:]
    @State private var detailsErrorBySelection: [
        WorkspaceDatabaseObjectSelection: String
    ] = [:]
    @State private var inspectorContext = WorkspaceQueryResultInspectorContext.empty
    @State private var isCommittingChanges = false
    @State private var changesTask: Task<Void, Never>?
    @State private var editErrorMessage = ""
    @State private var showsEditError = false
    @State private var showsDisableSafetyLock = false
    @State private var resultSection: WorkspaceSQLResultSection = .messages

    var body: some View {
        VStack(spacing: 0) {
            if !statementResults.isEmpty && !usesSingleResultLayout {
                HStack {
                    WorkspaceStatementResultTabs(
                        results: statementResults.filter(\.hasRowResult),
                        selection: $selectedStatementResultIndex,
                        section: Binding(
                            get: { displayedSection },
                            set: { resultSection = $0 }
                        )
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 12)
                .frame(height: WorkspaceStatementResultTabs.height)

                Divider()
            }

            WorkspaceGridSearchBar(controller: searchController)
                .frame(
                    height: searchController.isPresented && displayedSection == .statement
                        ? nil
                        : 0
                )
                .opacity(searchController.isPresented && displayedSection == .statement ? 1 : 0)
                .clipped()
                .accessibilityHidden(!searchController.isPresented || displayedSection != .statement)

            Group {
                if !statementResults.isEmpty && displayedSection == .messages {
                    WorkspaceSQLExecutionMessagesView(
                        results: statementResults, databaseType: databaseType
                    )
                } else if !statementResults.isEmpty && displayedSection == .summary {
                    WorkspaceSQLExecutionSummaryView(results: statementResults, highlightContext: highlightContext)
                } else if let page = displayedState.page, !page.columns.isEmpty {
                    resultTable(for: page)
                } else if usesSingleResultLayout && state.isRunning {
                    Color.clear
                } else {
                    emptyState
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            WorkspaceDatabaseDataProgressBar(isActive: state.isRunning)

            if !usesSingleResultLayout, displayedSection == .statement,
                let result = displayedResult {
                HStack(spacing: 8) {
                    Text("SQL")
                        .foregroundStyle(.secondary)
                    WorkspaceExecutedSQLControl(sql: result.statement.sql, highlightContext: highlightContext)
                        .font(.system(.callout, design: .monospaced))
                        .accessibilityIdentifier("executedQuerySQL")
                    Spacer(minLength: 0)
                }
                .font(.callout)
                .padding(.horizontal, 12)
                .frame(height: 28)

                Divider()
            }

            resultFooter
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .workspaceFocusedValue(\.workspacePendingChangesActions, pendingChangesRegistry.actions(for: contentID))
        .workspaceFocusedValue(
            \.workspaceDataExportActions,
            exportCommandActions
        )
        .workspaceFocusedValue(
            \.workspaceGridSearchActions,
            searchCommandActions
        )
        .onChange(of: state.isRunning, initial: true) { _, isRunning in
            if isRunning {
                resultSection = .messages
                insertFeedback = nil
                insertSheet = nil
            }
        }
        .onChange(of: displayedTablePage.map { columnScope(for: $0) }, initial: true) { _, scope in
            if let scope { columnPreferences.displayResult(scope, at: selectedStatementResultIndex) }
        }
        .onChange(of: databaseType, initial: true) {
            exportController.databaseType = databaseType
        }
        .onChange(of: displayedState.page?.store.id, initial: true) {
            _, resultID in
            if resultID == nil {
                searchController.clearSource()
                searchController.dismiss()
            }
            updateInspectorContext(
                WorkspaceQueryResultInspectorContext(page: displayedTablePage)
            )
        }
        .onChange(of: displayedSection) { _, _ in
            updateInspectorContext(
                WorkspaceQueryResultInspectorContext(page: displayedTablePage)
            )
        }
        .onChange(of: pendingCellUpdates, initial: true) { _, _ in
            publishPendingChangesActions()
        }
        .onChange(of: pendingRowDeletes, initial: true) { _, _ in
            publishPendingChangesActions()
        }
        .onChange(of: rowInsertEditor) { _, _ in
            publishPendingChangesActions()
        }
        .onChange(of: isCommittingChanges) { _, _ in
            publishPendingChangesActions()
        }
        .task(id: displayedState.page?.store.id) {
            await preloadEditableDetails()
        }
        .sheet(item: $insertSheet) { draft in
            WorkspaceQueryResultInsertSheet(editor: draft.editor) { editor in
                guard !state.isRunning, !isCommittingChanges,
                      displayedState.page?.store.id == draft.resultID,
                      editor.request == nil || editor.request?.selection == insertSelections[draft.resultID],
                      editor.request.map({ canStageChanges(for: $0.selection) }) ?? true
                else { throw WorkspaceDatabaseDataRowInsertError.editingContextChanged }
                // Validate SQL before replacing existing staged rows.
                if editor.isPresented {
                    for insert in try editor.makeInserts() {
                        _ = try WorkspaceSQLPreviewStatement.make(rowInsert: insert, databaseType: databaseType)
                    }
                }
                rowInsertEditor = editor
            }
        }
        .alert(
            AppCopy.current.text("无法修改查询结果", "Unable to Edit Query Result"),
            isPresented: $showsEditError
        ) {
            Button(AppCopy.current.text("好", "OK"), role: .cancel) {}
                .keyboardShortcut(.defaultAction)
        } message: {
            Text(editErrorMessage)
        }
        .alert(
            AppCopy.current.text("停用安全锁？", "Disable Safety Lock?"),
            isPresented: $showsDisableSafetyLock
        ) {
            Button(
                AppCopy.current.text(
                    "允许此工作区进行更改",
                    "Allow Changes for This Workspace"
                ),
                role: .destructive
            ) {
                safetyLock.disable()
                commitPendingChanges()
            }
            .keyboardShortcut(.defaultAction)
            Button(AppCopy.current.text("取消", "Cancel"), role: .cancel) {}
                .keyboardShortcut(.cancelAction)
        } message: {
            Text(
                AppCopy.current.text(
                    "查询结果的待处理修改会在一个事务中写入基础表。安全锁将在此工作区关闭前保持停用。",
                    "Pending query-result changes will be written to the base table in one transaction. Safety Lock will remain disabled until this workspace closes."
                )
            )
        }
        .onDisappear {
            changesTask?.cancel()
            pendingChangesRegistry.remove(for: contentID)
        }
        .accessibilityIdentifier("queryResultPane")
    }

    private func columnScope(for page: WorkspaceQueryResultPage) -> WorkspaceGridColumnScope {
        let identity = [currentDatabase ?? "", resultSchema ?? "", String(selectedStatementResultIndex),
                        displayedResult?.statement.sql ?? page.store.id.uuidString]
        return .result(identity, page.columns)
    }

    private func columnVisibility(for page: WorkspaceQueryResultPage) -> WorkspaceGridColumnVisibility {
        WorkspaceGridColumnVisibility(scope: columnScope(for: page), names: page.columns.map(\.name),
                                             preferences: columnPreferences)
    }

    private var resultFooter: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                if let page = displayedTablePage { WorkspaceGridRestoreMenu(visibility: columnVisibility(for: page)) }
                if displayedSection == .statement,
                   displayedResult?.hasRowResult == true,
                   displayedState.page?.rowCount ?? 0 > 0 {
                    WorkspaceGridSearchControl(controller: searchController)
                    if !state.isRunning {
                        WorkspaceDataExportControl(controller: exportController)
                    }
                }
            }
            .foregroundStyle(.primary)

            HStack(spacing: 6) {
                if displayedSection == .statement || statementResults.count <= 1 {
                    if let insertFeedback {
                        Text(insertFeedback).help(insertFeedback)
                    } else {
                        statusLabel
                    }
                } else {
                    Text(batchStatusMessage)
                }
                if state != .idle {
                    Text("·").accessibilityHidden(true)
                    Text("\(displayedSection == .statement ? displayedElapsedSeconds : elapsedSeconds, format: .number.precision(.fractionLength(3))) s")
                }
            }
            .lineLimit(1)
            .monospacedDigit()
            .frame(maxWidth: .infinity)

            if displayedSection == .statement,
               let page = displayedState.page,
               supportsDataEditing,
               databaseType == .mysql || databaseType == .postgresql {
                if rowInsertEditor.isPresented {
                    Button(AppCopy.current.text(
                        "待新增 \(rowInsertEditor.rowCount) 行",
                        "\(rowInsertEditor.rowCount) Pending Inserts"
                    )) {
                        presentRowInsert(for: page, appending: false)
                    }
                    .disabled(isCommittingChanges || state.isRunning
                        || rowInsertEditor.request?.selection != insertSelections[page.store.id])
                    .accessibilityIdentifier("queryResultPendingInsertsButton")
                }
                Button(AppCopy.current.text("新增行", "Add Row"), systemImage: "plus") {
                    presentRowInsert(for: page, appending: true)
                }
                .disabled(!canInsertRow(for: page))
                .help(AppCopy.current.text(
                    "向来源明确的单表查询新增数据；字段信息读取完成后可用。",
                    "Add rows to an unambiguous single-table query once column details are loaded."
                ))
                .accessibilityIdentifier("addQueryResultRowButton")
            }

            if !state.isRunning {
                Button(AppCopy.current.text("关闭结果", "Close Results"), systemImage: "xmark", action: dismiss)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help(AppCopy.current.text("关闭结果", "Close Results"))
                    .accessibilityIdentifier("closeQueryResultsButton")
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .frame(height: 36)
    }

    @ViewBuilder
    private var emptyState: some View {
        switch displayedState {
        case .idle:
            ContentUnavailableView(
                statementResults.isEmpty
                    ? AppCopy.current.text("暂无结果", "No Results")
                    : AppCopy.current.text("等待执行", "Pending"),
                systemImage: statementResults.isEmpty ? "tablecells" : "clock",
                description: Text(
                    statementResults.isEmpty
                        ? AppCopy.current.text(
                            "运行 SQL 语句后即可查看结果。",
                            "Run a SQL statement to see its result."
                        )
                        : AppCopy.current.text(
                            "此语句尚未运行。",
                            "This statement has not run yet."
                        )
                )
            )
        case .running:
            ProgressView(AppCopy.current.text("正在执行查询…", "Executing query..."))
                .controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .stopped:
            ContentUnavailableView(
                AppCopy.current.text("查询已停止", "Query Stopped"),
                systemImage: "stop.circle",
                description: Text(
                    AppCopy.current.text("未收到任何行。", "No rows were received.")
                )
            )
        case let .completed(page):
            ContentUnavailableView(
                AppCopy.current.text("没有数据行", "No Rows"),
                systemImage: "tablecells",
                description: Text(
                    page.columns.isEmpty
                        ? AppCopy.current.text(
                            "语句已完成，但没有返回行结果。",
                            "The statement completed without a row result."
                        )
                        : AppCopy.current.text(
                            "查询未返回任何行。",
                            "The query returned no rows."
                        )
                )
            )
        case let .failed(message, _):
            ContentUnavailableView {
                Label(
                    AppCopy.current.text("查询失败", "Query Failed"),
                    systemImage: "exclamationmark.triangle"
                )
            } description: {
                Text(message)
            }
        case let .skipped(reason):
            ContentUnavailableView(
                AppCopy.current.text("已跳过语句", "Statement Skipped"),
                systemImage: "forward.end",
                description: Text(reason)
            )
        }
    }

    @ViewBuilder
    private var statusLabel: some View {
        switch displayedState {
        case .idle:
            Text(AppCopy.current.ready)
        case let .running(page):
            Text(
                AppCopy.current.text(
                    "正在获取 \(page?.rowCount ?? 0) 行…",
                    "Fetching \(page?.rowCount ?? 0) rows..."
                )
            )
                .monospacedDigit()
        case let .stopped(page):
            Label(
                AppCopy.current.text(
                    "已停止，共 \(page?.rowCount ?? 0) 行",
                    "Stopped at \(page?.rowCount ?? 0) rows"
                ),
                systemImage: "stop.fill"
            )
            .monospacedDigit()
        case let .completed(page):
            Text(displayedResult?.rowCountMessage ?? AppCopy.current.rowCount(page.rowCount))
                .monospacedDigit()
        case let .failed(message, page):
            Label(
                page.map {
                    AppCopy.current.text(
                        "\($0.rowCount) 行 - \(message)",
                        "\($0.rowCount) rows - \(message)"
                    )
                } ?? message,
                systemImage: "exclamationmark.triangle"
            )
            .lineLimit(1)
        case let .skipped(reason):
            Label(reason, systemImage: "forward.end")
                .lineLimit(1)
        }
    }

    private var displayedResult: WorkspaceStatementResult? {
        guard statementResults.indices.contains(selectedStatementResultIndex)
        else {
            return nil
        }
        return statementResults[selectedStatementResultIndex]
    }

    private var displayedState: WorkspaceQueryExecutionState {
        displayedResult?.state ?? state
    }

    private var displayedElapsedSeconds: Double {
        displayedResult?.elapsedSeconds ?? elapsedSeconds
    }

    private var displayedSection: WorkspaceSQLResultSection {
        if usesSingleResultLayout {
            return .statement
        }
        if resultSection == .statement, displayedResult?.hasRowResult != true {
            return .messages
        }
        return resultSection
    }

    private var usesSingleResultLayout: Bool {
        guard statementResults.count == 1, let result = statementResults.first else {
            return false
        }
        // Reserve the table layout before a single read starts returning rows.
        // Use the actual columns for statements such as INSERT ... RETURNING.
        return result.statement.kind == .read || result.hasRowResult
    }

    private var displayedTablePage: WorkspaceQueryResultPage? {
        displayedSection == .statement ? displayedState.page : nil
    }

    private var batchStatusMessage: String {
        if state.isRunning {
            return AppCopy.current.text("正在执行…", "Executing...")
        }
        let completed = statementResults.filter {
            if case .completed = $0.state { true } else { false }
        }.count
        let failed = statementResults.filter {
            if case .failed = $0.state { true } else { false }
        }.count
        let skipped = statementResults.filter {
            if case .skipped = $0.state { true } else { false }
        }.count
        if failed == 0, case let .failed(message, _) = state {
            return message
        }
        let stopped = statementResults.filter {
            if case .stopped = $0.state { true } else { false }
        }.count
        return AppCopy.current.text(
            "成功 \(completed) · 失败 \(failed) · 跳过 \(skipped) · 停止 \(stopped)",
            "Succeeded \(completed) · Failed \(failed) · Skipped \(skipped) · Stopped \(stopped)"
        )
    }

    private var exportCommandActions: WorkspaceDataExportCommandActions? {
        guard displayedSection == .statement,
            displayedResult?.hasRowResult == true,
            displayedState.page?.rowCount ?? 0 > 0 else { return nil }
        return WorkspaceDataExportCommandActions(
            export: { exportController.presentOptions() }
        )
    }

    private var searchCommandActions: WorkspaceGridSearchCommandActions? {
        guard displayedSection == .statement,
            displayedResult?.hasRowResult == true,
            displayedState.page?.rowCount ?? 0 > 0 else { return nil }
        return WorkspaceGridSearchCommandActions(
            search: searchController.present
        )
    }

    private func pendingUpdates(
        for page: WorkspaceQueryResultPage
    ) -> [WorkspaceDatabaseInspectorPendingUpdate] {
        pendingCellUpdates.filter { $0.resultID == page.store.id }
            .map(\.pendingUpdate)
    }

    @ViewBuilder
    private func resultTable(
        for page: WorkspaceQueryResultPage
    ) -> some View {
        WorkspaceQueryResultTable(
            columnVisibility: columnVisibility(for: page),
            page: page,
            nullDisplayText: preferences.tableNullDisplayStyle.displayText,
            emptyStringDisplayText:
                preferences.tableEmptyStringDisplayStyle.displayText,
            copyIncludesColumnNames: preferences.copyIncludesColumnNames,
            formatsTimestamps: preferences.formatsTimestamps,
            sqlHeaderConfiguration: sqlHeaderConfiguration(for: page),
            cellFont: preferences.dataGridFont(),
            exportController: exportController,
            searchController: searchController,
            pendingUpdates: pendingUpdates(for: page),
            pendingDeleteRowIndexes: pendingDeleteRowIndexes(for: page),
            cellEditRequest: { target in
                cellEditRequest(for: target, page: page)
            },
            prepareCellEdit: { target in
                prepareInlineCellEdit(target, page: page)
            },
            updateCellEdit: { context, mutation in
                updateInlineCellEdit(context, mutation: mutation, page: page)
            },
            discardPendingUpdates: { updates in
                discardPendingUpdates(updates, for: page)
            },
            deleteRows: deleteRowsAction(for: page),
            updateInspectorContext: { context in
                publishInspectorContext(context, page: page)
            }
        )
    }

    private func pendingDeleteRowIndexes(
        for page: WorkspaceQueryResultPage
    ) -> IndexSet {
        IndexSet(
            pendingRowDeletes
                .filter { $0.resultID == page.store.id }
                .map(\.rowIndex)
        )
    }

    private func canDeleteRows(
        for page: WorkspaceQueryResultPage
    ) -> Bool {
        guard
            !isCommittingChanges,
            let selection = editableSelection(for: page),
            let details = detailsBySelection[selection],
            details.columns.contains(where: { $0.key.uppercased() == "PRI" }),
            canStageChanges(for: selection)
        else {
            return false
        }
        return true
    }

    private func deleteRowsAction(
        for page: WorkspaceQueryResultPage
    ) -> (@MainActor (IndexSet) -> Void)? {
        guard canDeleteRows(for: page) else { return nil }
        return { rows in
            deleteRows(rows, for: page)
        }
    }

    private func deleteRows(
        _ rowIndexes: IndexSet,
        for page: WorkspaceQueryResultPage
    ) {
        guard
            !isCommittingChanges,
            !rowIndexes.isEmpty,
            let selection = editableSelection(for: page),
            let details = detailsBySelection[selection],
            canStageChanges(for: selection)
        else { return }

        let existingDeletes = pendingRowDeletes.filter {
            $0.resultID == page.store.id && rowIndexes.contains($0.rowIndex)
        }
        if existingDeletes.count == rowIndexes.count {
            pendingRowDeletes.removeAll { pending in
                existingDeletes.contains(pending)
            }
            for pending in existingDeletes {
                for update in pending.replacedUpdates {
                    guard
                        !pendingCellUpdates.contains(where: {
                            $0.resultID == page.store.id
                                && $0.rowIndex == pending.rowIndex
                                && $0.matches(update.update)
                        }),
                        let dataColumnIndex = page.columns.first(where: {
                            $0.sourceColumnName == update.update.columnName
                        })?.id
                    else { continue }
                    pendingCellUpdates.append(
                        WorkspaceQueryResultPendingCellUpdate(
                            resultID: page.store.id,
                            rowIndex: pending.rowIndex,
                            dataColumnIndex: dataColumnIndex,
                            pendingUpdate: update
                        )
                    )
                }
            }
            return
        }

        let rowsToDelete = rowIndexes.filter { index in
            !existingDeletes.contains { $0.rowIndex == index }
        }
        var preparedDeletes: [WorkspaceQueryResultPendingDelete] = []
        do {
            for rowIndex in rowsToDelete {
                guard let row = page.row(at: rowIndex) else {
                    throw WorkspaceDatabaseDataRowDeleteError.rowUnavailable
                }
                let rowDelete = try WorkspaceQueryResultEditing.deleteRequest(
                    selection: selection,
                    row: row,
                    columns: page.columns,
                    metadata: details.columns
                )
                let replacedUpdates = pendingCellUpdates.filter {
                    $0.resultID == page.store.id
                        && $0.rowIndex == rowIndex
                        && $0.pendingUpdate.applies(
                            to: row,
                            columns: page.columns
                        )
                }.map(\.pendingUpdate)
                preparedDeletes.append(
                    WorkspaceQueryResultPendingDelete(
                        resultID: page.store.id,
                        rowIndex: rowIndex,
                        pendingDelete: WorkspaceDatabaseInspectorPendingDelete(
                            rowDelete: rowDelete,
                            replacedUpdates: replacedUpdates
                        )
                    )
                )
            }
        } catch {
            presentEditError(error.localizedDescription)
            return
        }

        pendingRowDeletes.append(contentsOf: preparedDeletes)
        let replacedUpdates = preparedDeletes.flatMap(\.replacedUpdates)
        let deletedRowIndexes = Set(preparedDeletes.map(\.rowIndex))
        pendingCellUpdates.removeAll {
            $0.resultID == page.store.id
                && deletedRowIndexes.contains($0.rowIndex)
                && replacedUpdates.contains($0.pendingUpdate)
        }
    }

    private func publishInspectorContext(
        _ context: WorkspaceQueryResultInspectorContext,
        page: WorkspaceQueryResultPage
    ) {
        inspectorContext = context
        let context = context.withColumnDetails(
            sqlHeaderConfiguration(for: page)?.columnDetails ?? [:]
        )
        guard let selection = editableSelection(for: page),
              let details = detailsBySelection[selection] else {
            updateInspectorContext(context)
            return
        }
        updateInspectorContext(
            context.withDataEditing(
                details: details,
                selection: selection,
                pendingUpdates: pendingUpdates(for: page),
                isUpdatingValue: isCommittingChanges,
                applyMutation: { field, mutation in
                    guard case let .loaded(rowIndexes, dataColumnIndex) =
                        field.source,
                        let rowIndex = rowIndexes.first
                    else { return }
                    let inlineContext = WorkspaceDatabaseDataCellInlineEditContext(
                        rowIndex: rowIndex,
                        dataColumnIndex: dataColumnIndex,
                        columnName: field.name,
                        initialText: field.editableText,
                        initialMutation: mutation
                    )
                    updateInlineCellEdit(
                        inlineContext,
                        mutation: mutation,
                        page: page
                    )
                }
            )
        )
    }

    private func prepareInlineCellEdit(
        _ target: WorkspaceDatabaseDataCellEditTarget,
        page: WorkspaceQueryResultPage
    ) -> WorkspaceDatabaseDataCellInlineEditContext? {
        guard !isCommittingChanges else { return nil }
        guard
            let selection = editableSelection(for: page)
        else {
            return nil
        }
        if !canStageChanges(for: selection)
        {
            presentEditError(
                AppCopy.current.text(
                    "请先提交或放弃当前基础表的待处理修改。",
                    "Commit or discard the pending changes for the current base table first."
                )
            )
            return nil
        }
        guard let details = detailsBySelection[selection] else {
            if let message = detailsErrorBySelection[selection] {
                presentEditError(message)
            }
            return nil
        }
        do {
            return try WorkspaceLoadedDataCellEditing.inlineContext(
                selection: selection,
                target: WorkspaceQueryResultEditing.editTarget(selection: selection, target: target, metadata: details.columns),
                details: details,
                pendingUpdates: pendingCellUpdates.filter {
                    $0.resultID == page.store.id
                }.map(\.pendingUpdate)
            )
        } catch {
            presentEditError(error.localizedDescription)
            return nil
        }
    }

    private func cellEditRequest(
        for target: WorkspaceDatabaseDataCellEditTarget,
        page: WorkspaceQueryResultPage
    ) -> WorkspaceDatabaseDataCellEditRequest? {
        guard !isCommittingChanges,
              target.column?.origin != nil,
              let selection = editableSelection(for: page),
              canStageChanges(for: selection)
        else {
            return nil
        }
        guard let details = detailsBySelection[selection] else { return nil }
        return try? WorkspaceDatabaseDataCellEditRequest.make(
            selection: selection,
            target: WorkspaceQueryResultEditing.editTarget(selection: selection, target: target, metadata: details.columns),
            details: details
        )
    }

    private func updateInlineCellEdit(
        _ context: WorkspaceDatabaseDataCellInlineEditContext,
        mutation: WorkspaceDatabaseInspectorMutation,
        page: WorkspaceQueryResultPage
    ) {
        guard
            let selection = editableSelection(for: page),
            let details = detailsBySelection[selection],
            let row = page.cachedRow(at: context.rowIndex),
            canStageChanges(for: selection)
        else { return }
        let target = WorkspaceDatabaseDataCellEditTarget(
            rowIndex: context.rowIndex,
            dataColumnIndex: context.dataColumnIndex,
            columns: page.columns,
            row: row
        )
        do {
            let request = try WorkspaceDatabaseDataCellEditRequest.make(
                selection: selection,
                target: WorkspaceQueryResultEditing.editTarget(selection: selection, target: target, metadata: details.columns),
                details: details
            )
            let update = try WorkspaceLoadedDataCellEditing.update(
                request: request,
                mutation: mutation
            )
            stageCellUpdate(
                update,
                target: target,
                resultID: page.store.id
            )
        } catch WorkspaceDatabaseDataCellEditError.unchangedValue {
            pendingCellUpdates.removeAll {
                $0.resultID == page.store.id
                    && $0.pendingUpdate.applies(
                        to: row,
                        columns: page.columns,
                        dataColumnIndex: context.dataColumnIndex
                    )
            }
        } catch {
            presentEditError(error.localizedDescription)
        }
    }

    private func stageCellUpdate(
        _ update: WorkspaceDatabaseDataCellUpdate,
        target: WorkspaceDatabaseDataCellEditTarget,
        resultID: UUID
    ) {
        guard canStageChanges(for: update.selection) else {
            presentEditError(
                AppCopy.current.text(
                    "请先提交或放弃当前基础表的待处理修改。",
                    "Commit or discard the pending changes for the current base table first."
                )
            )
            return
        }
        let pending = WorkspaceQueryResultPendingCellUpdate(
            resultID: resultID,
            rowIndex: target.rowIndex,
            dataColumnIndex: target.dataColumnIndex,
            pendingUpdate: WorkspaceDatabaseInspectorPendingUpdate(update: update)
        )
        if let index = pendingCellUpdates.firstIndex(where: {
            $0.resultID == resultID && $0.matches(update)
        }) {
            pendingCellUpdates[index] = pending
        } else {
            pendingCellUpdates.append(pending)
        }
    }

    private func discardPendingUpdates(
        _ updates: [WorkspaceDatabaseInspectorPendingUpdate],
        for page: WorkspaceQueryResultPage
    ) {
        guard !isCommittingChanges, !updates.isEmpty else { return }
        pendingCellUpdates.removeAll { pending in
            pending.resultID == page.store.id
                && updates.contains(pending.pendingUpdate)
        }
    }

    private func sqlHeaderConfiguration(
        for page: WorkspaceQueryResultPage
    ) -> WorkspaceSQLGridHeaderConfiguration? {
        guard databaseType == .mysql || databaseType == .postgresql || databaseType == .doris else {
            return nil
        }
        let details = WorkspaceQueryResultColumnMetadata.resolve(columns: page.columns, currentDatabase: currentDatabase,
            details: detailsBySelection.mapValues(\.columns))
        return WorkspaceSQLGridHeaderConfiguration(
            showsComments: preferences.showsSQLColumnComments,
            showsTypes: preferences.showsSQLColumnTypes,
            columnDetails: details
        )
    }

    private func preloadEditableDetails() async {
        guard let page = displayedState.page else { return }
        let sql = displayedResult?.statement.sql
        // Resolve each source separately so aliases and joins show the correct comment.
        let selections = WorkspaceQueryResultColumnMetadata.selections(columns: page.columns, currentDatabase: currentDatabase)
        for selection in selections {
            guard !Task.isCancelled else { return }
            guard detailsBySelection[selection] == nil else { continue }
            do {
                let details = try await fetchDetails(selection)
                try Task.checkCancellation()
                detailsBySelection[selection] = details
                detailsErrorBySelection[selection] = nil
                publishInspectorContext(inspectorContext, page: page)
            } catch is CancellationError {
                return
            } catch {
                detailsErrorBySelection[selection] = error.localizedDescription
            }
        }
        guard !Task.isCancelled, displayedState.page?.store.id == page.store.id,
              let sql, supportsDataEditing,
              databaseType == .mysql || databaseType == .postgresql else { return }
        do {
            let parser = try SQLStructuralParser()
            let syntax = try await parser.parse(.init(revision: .init(1), text: sql))
            try Task.checkCancellation()
            guard displayedState.page?.store.id == page.store.id else { return }
            insertSelections[page.store.id] = WorkspaceQueryResultInsertion.selection(
                columns: page.columns, currentDatabase: currentDatabase,
                databaseType: databaseType, supportsDataEditing: supportsDataEditing,
                syntax: syntax
            )
        } catch {
            // Insertion stays unavailable if the SQL cannot be resolved safely.
            insertSelections[page.store.id] = nil
        }
    }

    private func canInsertRow(for page: WorkspaceQueryResultPage) -> Bool {
        guard !state.isRunning, !isCommittingChanges,
              let selection = insertSelections[page.store.id],
              detailsBySelection[selection] != nil,
              canStageChanges(for: selection) else { return false }
        return true
    }

    private func presentRowInsert(for page: WorkspaceQueryResultPage, appending: Bool) {
        guard !state.isRunning, !isCommittingChanges else { return }
        var editor = rowInsertEditor
        if appending {
            guard canInsertRow(for: page), let selection = insertSelections[page.store.id],
                  let details = detailsBySelection[selection] else { return }
            do {
                if editor.isPresented {
                    editor.appendRow()
                } else {
                    editor.present(try WorkspaceDatabaseDataRowInsertRequest.make(selection: selection, details: details))
                }
            } catch {
                presentEditError(error.localizedDescription)
                return
            }
        }
        guard editor.isPresented else { return }
        // A pending insert can be inspected only from its own base table.
        guard editor.request?.selection == insertSelections[page.store.id] else { return }
        insertSheet = WorkspaceQueryResultInsertDraft(resultID: page.store.id, editor: editor)
    }

    private func editableSelection(
        for page: WorkspaceQueryResultPage
    ) -> WorkspaceDatabaseObjectSelection? {
        guard supportsDataEditing else { return nil }
        return WorkspaceQueryResultEditing.selection(
            for: page,
            currentDatabase: currentDatabase
        )
    }

    private var pendingChangeSelection: WorkspaceDatabaseObjectSelection? {
        pendingCellUpdates.first?.pendingUpdate.update.selection
            ?? pendingRowDeletes.first?.rowDelete.selection
            ?? rowInsertEditor.request?.selection
    }

    private func canStageChanges(
        for selection: WorkspaceDatabaseObjectSelection
    ) -> Bool {
        pendingChangeSelection.map { $0 == selection } ?? true
    }

    private var pendingChangesActions: WorkspacePendingChangesActions? {
        guard !pendingCellUpdates.isEmpty || !pendingRowDeletes.isEmpty || rowInsertEditor.isPresented else {
            return nil
        }
        let changeSet = WorkspaceDatabaseDataChangeSet(
            updates: pendingCellUpdates.map(\.pendingUpdate.update),
            inserts: (try? rowInsertEditor.makeInserts()) ?? [],
            deletes: pendingRowDeletes.map(\.rowDelete)
        )
        let deleteStatements = changeSet.deletes.compactMap {
            try? WorkspaceSQLPreviewStatement.make(
                rowDelete: $0,
                databaseType: databaseType
            )
        }
        let updateStatements = changeSet.rowUpdates.compactMap {
            try? WorkspaceSQLPreviewStatement.make(
                rowUpdate: $0,
                databaseType: databaseType
            )
        }
        let insertStatements = changeSet.inserts.compactMap {
            try? WorkspaceSQLPreviewStatement.make(rowInsert: $0, databaseType: databaseType)
        }
        return WorkspacePendingChangesActions(
            hasChanges: true,
            statements: deleteStatements + updateStatements + insertStatements,
            canCommit: insertStatements.count == changeSet.inserts.count,
            isCommitting: isCommittingChanges,
            discard: discardPendingChanges,
            preview: {},
            commit: requestCommitPendingChanges
        )
    }

    private func publishPendingChangesActions() {
        if let pendingChangesActions {
            pendingChangesRegistry.update(pendingChangesActions, for: contentID)
        } else {
            pendingChangesRegistry.remove(for: contentID)
        }
    }

    private func discardPendingChanges() {
        guard !isCommittingChanges else { return }
        pendingCellUpdates.removeAll()
        pendingRowDeletes.removeAll()
        rowInsertEditor.dismiss()
    }

    private func requestCommitPendingChanges() {
        guard
            (!pendingCellUpdates.isEmpty || !pendingRowDeletes.isEmpty || rowInsertEditor.isPresented),
            !isCommittingChanges
        else { return }
        if safetyLock.isEnabled {
            showsDisableSafetyLock = true
        } else {
            commitPendingChanges()
        }
    }

    private func commitPendingChanges() {
        guard
            (!pendingCellUpdates.isEmpty || !pendingRowDeletes.isEmpty || rowInsertEditor.isPresented),
            !isCommittingChanges
        else { return }
        let capturedUpdates = pendingCellUpdates
        let capturedDeletes = pendingRowDeletes
        let capturedInserts: [WorkspaceDatabaseDataRowInsert]
        do {
            capturedInserts = rowInsertEditor.isPresented ? try rowInsertEditor.makeInserts() : []
        } catch {
            presentEditError(error.localizedDescription)
            return
        }
        let changeSet = WorkspaceDatabaseDataChangeSet(
            updates: capturedUpdates.map(\.pendingUpdate.update),
            inserts: capturedInserts,
            deletes: capturedDeletes.map(\.rowDelete)
        )
        isCommittingChanges = true
        changesTask = Task { @MainActor in
            defer {
                isCommittingChanges = false
                changesTask = nil
            }
            do {
                try await applyChanges(changeSet)
                if !capturedInserts.isEmpty {
                    // Generated IDs/defaults and SELECT filters/order are server-owned.
                    // Do not fabricate rows in the cached query result or replay SQL.
                    rowInsertEditor.dismiss()
                    insertFeedback = AppCopy.current.text(
                        "已新增 \(capturedInserts.count) 行 · 请重新运行查询",
                        "Inserted \(capturedInserts.count) rows · Run the query again"
                    )
                }
                do {
                    for (resultID, updates) in Dictionary(
                        grouping: capturedUpdates,
                        by: \.resultID
                    ) {
                        guard let store = resultStore(identifiedBy: resultID) else {
                            continue
                        }
                        try await store.apply(updates.map(\.mutation))
                    }
                    for (resultID, deletes) in Dictionary(
                        grouping: capturedDeletes,
                        by: \.resultID
                    ) {
                        guard let store = resultStore(identifiedBy: resultID)
                        else { continue }
                        try await store.remove(
                            rowsAt: IndexSet(deletes.map(\.rowIndex))
                        )
                    }
                    pendingCellUpdates.removeAll {
                        capturedUpdates.contains($0)
                    }
                    pendingRowDeletes.removeAll {
                        capturedDeletes.contains($0)
                    }
                } catch is CancellationError {
                    pendingCellUpdates.removeAll {
                        capturedUpdates.contains($0)
                    }
                    pendingRowDeletes.removeAll {
                        capturedDeletes.contains($0)
                    }
                    return
                } catch {
                    pendingCellUpdates.removeAll {
                        capturedUpdates.contains($0)
                    }
                    pendingRowDeletes.removeAll {
                        capturedDeletes.contains($0)
                    }
                    presentEditError(
                        AppCopy.current.text(
                            "修改已保存到数据库，但无法刷新当前查询结果。请重新运行查询。\n\n\(error.localizedDescription)",
                            "The changes were saved to the database, but the current query result could not be refreshed. Run the query again.\n\n\(error.localizedDescription)"
                        )
                    )
                }
            } catch is CancellationError {
                return
            } catch {
                presentEditError(error.localizedDescription)
            }
        }
    }

    private func resultStore(identifiedBy id: UUID) -> WorkspaceQueryResultStore? {
        statementResults.lazy.compactMap(\.state.page).first {
            $0.store.id == id
        }?.store ?? (state.page?.store.id == id ? state.page?.store : nil)
    }

    private func presentEditError(_ message: String) {
        editErrorMessage = message
        showsEditError = true
    }
}
