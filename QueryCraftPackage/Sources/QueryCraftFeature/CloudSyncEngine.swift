import CloudKit
import Foundation
import os

/// Platform storage behind iCloud sync (desktop SQLite, mobile JSON).
protocol CloudSyncLocalStore: Sendable {
    func prepareLocalChanges() async throws
    func isSyncEnabled(for key: CloudSyncKey, value: CloudSyncValue?) async throws -> Bool
    /// Current local value, or nil when it no longer exists locally.
    func value(for key: CloudSyncKey) async throws -> CloudSyncValue?
    /// Every syncable local item, used for the first upload.
    func allKeys() async throws -> [CloudSyncKey]
    /// Applies changes fetched from iCloud without recording them as local
    /// edits. Saved queries whose connection is missing are returned so they
    /// can be retried after the connection arrives.
    func apply(_ changes: [CloudSyncRemoteChange]) async throws -> [CloudSyncSavedQuery]
}

extension CloudSyncLocalStore {
    func prepareLocalChanges() async throws {}
    func isSyncEnabled(for key: CloudSyncKey, value: CloudSyncValue?) async throws -> Bool { true }

    func enqueueInitialChanges(in metadata: CloudSyncMetadataStore, changedAt: Date) async throws {
        var enabled: [CloudSyncKey] = []
        for key in try await allKeys() {
            if try await isSyncEnabled(for: key, value: nil) { enabled.append(key) }
        }
        try Task.checkCancellation()
        // Refetching after a scope change must not manufacture pending uploads
        // for disabled categories. Existing unsent edits keep their own version.
        try metadata.enqueue(enabled, deleted: false, changedAt: changedAt, replaceExisting: false)
    }
}

protocol CloudSyncEngineRunning: Sendable {
    func start(initialMerge: Bool) async throws
    func stop() async
    func synchronize() async throws
}

enum CloudSyncEngineEvent: Sendable {
    case syncing
    case synced(Date)
    case failed(String)
    case accountChanged
    case remoteChangesApplied
}

/// Drives CKSyncEngine against the private database. Conflicts resolve per
/// record by last writer (`modifiedAt`); a local edit made after a remote
/// deletion recreates the item instead of losing it.
actor CloudSyncEngine: CKSyncEngineDelegate, CloudSyncEngineRunning {
    static let zoneID = CKRecordZone.ID(zoneName: CloudSyncKey.zoneName)
    nonisolated static func key(in recordID: CKRecord.ID) -> CloudSyncKey? {
        guard recordID.zoneID == zoneID else { return nil }
        return CloudSyncKey(recordName: recordID.recordName)
    }
    private static let logger = Logger(subsystem: "io.github.future0923.QueryCraft", category: "CloudSync")

    private let database: CKDatabase
    private let metadata: CloudSyncMetadataStore
    private let local: any CloudSyncLocalStore
    private let report: @Sendable (CloudSyncEngineEvent) async -> Void
    private let hasAccess: @Sendable () async -> Bool
    private let automaticallySync: Bool
    private var engine: CKSyncEngine?
    private var callbackFailure: (any Error)?
    private var needsFullRefetch = false
    /// Outbox version captured when a record was handed to CloudKit.
    private var sentVersions: [String: Int] = [:]

    init(
        database: CKDatabase,
        metadata: CloudSyncMetadataStore,
        local: any CloudSyncLocalStore,
        report: @escaping @Sendable (CloudSyncEngineEvent) async -> Void,
        hasAccess: @escaping @Sendable () async -> Bool = { true },
        automaticallySync: Bool = false
    ) {
        self.database = database
        self.metadata = metadata
        self.local = local
        self.report = report
        self.hasAccess = hasAccess
        self.automaticallySync = automaticallySync
    }

    var isRunning: Bool { engine != nil }

    /// Starts syncing. `initialMerge` uploads every local item that iCloud
    /// does not already have newer data for.
    func start(initialMerge: Bool) async throws {
        guard engine == nil else { return }
        let serialization = try metadata.state(CloudSyncMetadataStore.engineStateKey)
            .flatMap { try? JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: $0) }
        var configuration = CKSyncEngine.Configuration(
            database: database,
            stateSerialization: serialization,
            delegate: self
        )
        // The shared controller schedules local-edit, foreground and periodic
        // sync. CloudKit must not independently start requests past an expired
        // entitlement, bypassing that authorization boundary.
        configuration.automaticallySync = automaticallySync
        let engine = CKSyncEngine(configuration)
        self.engine = engine
        if serialization == nil {
            engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zoneID))])
        }
        try await local.prepareLocalChanges()
        if initialMerge {
            // Epoch timestamps make existing iCloud data win over the local
            // copy; real edits recorded meanwhile keep their own time.
            try await local.enqueueInitialChanges(in: metadata, changedAt: Date(timeIntervalSince1970: 0))
        }
        try await synchronize()
    }

    func stop() async {
        let previous = engine
        engine = nil
        sentVersions.removeAll()
        // Cancellation must not inherit a CloudKit delegate task-local context.
        try? await CloudSyncTaskBoundary.run { await previous?.cancelOperations() }
    }

    /// Fetches remote changes first, then sends pending local edits.
    func synchronize() async throws {
        // Database observations can originate inside a CloudKit delegate
        // callback. Task {} inherits CloudKit's task-local callback marker,
        // even after a debounce sleep; crossing an actor does not clear it.
        try await CloudSyncTaskBoundary.run { [weak self] in
            try await self?.performSynchronization()
        }
    }

    private func performSynchronization() async throws {
        guard await hasAccess(), engine != nil else { return }
        if needsFullRefetch {
            await engine?.cancelOperations()
            var configuration = CKSyncEngine.Configuration(database: database, stateSerialization: nil, delegate: self)
            configuration.automaticallySync = automaticallySync
            engine = CKSyncEngine(configuration)
            needsFullRefetch = false
        }
        guard let engine else { return }
        callbackFailure = nil
        await report(.syncing)
        do {
            try await local.prepareLocalChanges()
            try await engine.fetchChanges(.init(scope: .zoneIDs([Self.zoneID])))
            if let callbackFailure { throw callbackFailure }
            guard await hasAccess(), self.engine === engine else { return }
            await queueLocalChanges()
            try await engine.sendChanges(.init(scope: .zoneIDs([Self.zoneID])))
            if let callbackFailure { throw callbackFailure }
            await report(.synced(.now))
        } catch {
            Self.log(error, context: "synchronize")
            await report(.failed(Self.describe(error)))
            throw error
        }
    }

    /// Hands the outbox to CKSyncEngine; it schedules the upload itself.
    func queueLocalChanges() async {
        guard let engine else { return }
        let entries: [CloudSyncOutboxEntry]
        do { entries = try metadata.outbox() } catch {
            callbackFailure = error
            await report(.failed(Self.describe(error)))
            return
        }
        // Replace a queued delete with a later save (or vice versa), including
        // SSH account edits made while an earlier sync was offline.
        let obsolete = entries.map { entry -> CKSyncEngine.PendingRecordZoneChange in
            let id = entry.key.recordID(zoneID: Self.zoneID)
            return entry.isDeletion ? .saveRecord(id) : .deleteRecord(id)
        }
        engine.state.remove(pendingRecordZoneChanges: obsolete)
        let pending = Set(engine.state.pendingRecordZoneChanges)
        let changes = entries.map { entry -> CKSyncEngine.PendingRecordZoneChange in
            let id = entry.key.recordID(zoneID: Self.zoneID)
            return entry.isDeletion ? .deleteRecord(id) : .saveRecord(id)
        }.filter { !pending.contains($0) }
        if !changes.isEmpty {
            engine.state.add(pendingRecordZoneChanges: changes)
        }
    }

    // MARK: CKSyncEngineDelegate

    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        guard engine === syncEngine else { return }
        do {
            switch event {
            case let .stateUpdate(update):
                guard !needsFullRefetch else { return }
                try metadata.setState(
                    try JSONEncoder().encode(update.stateSerialization),
                    for: CloudSyncMetadataStore.engineStateKey
                )
            case let .accountChange(change):
                switch change.changeType {
                case .signIn:
                    break
                case .signOut, .switchAccounts:
                    try metadata.resetServerState()
                    engine = nil
                    await report(.accountChanged)
                @unknown default:
                    break
                }
            case let .fetchedDatabaseChanges(changes):
                if changes.deletions.contains(where: { $0.zoneID == Self.zoneID }) {
                    // iCloud data was cleared. Keep local data and upload it again.
                    try metadata.resetServerState()
                    syncEngine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zoneID))])
                    try await local.enqueueInitialChanges(in: metadata, changedAt: .now)
                    await queueLocalChanges()
                }
            case let .fetchedRecordZoneChanges(changes):
                do {
                    try await applyFetched(modifications: changes.modifications.map(\.record),
                                           deletions: changes.deletions.map(\.recordID))
                } catch {
                    // A locked vault or failed local write must not consume the
                    // fetch cursor and permanently lose the remote SSH account.
                    needsFullRefetch = true
                    try metadata.setState(nil, for: CloudSyncMetadataStore.engineStateKey)
                    throw error
                }
            case let .sentRecordZoneChanges(sent):
                try await handleSent(sent, syncEngine: syncEngine)
            case let .sentDatabaseChanges(sent):
                for failure in sent.failedZoneSaves {
                    callbackFailure = failure.error
                    await report(.failed(Self.describe(failure.error)))
                }
            case .didFetchChanges, .didSendChanges:
                break // synchronize reports success only after local application and sending
            case .willFetchChanges, .willSendChanges, .willFetchRecordZoneChanges, .didFetchRecordZoneChanges:
                break
            @unknown default:
                break
            }
        } catch {
            callbackFailure = error
            await report(.failed(Self.describe(error)))
        }
    }

    func nextFetchChangesOptions(
        _ context: CKSyncEngine.FetchChangesContext,
        syncEngine: CKSyncEngine
    ) async -> CKSyncEngine.FetchChangesOptions {
        var options = context.options
        options.scope = .zoneIDs(options.scope.contains(Self.zoneID) ? [Self.zoneID] : [])
        return options
    }

    func nextRecordZoneChangeBatch(
        _ context: CKSyncEngine.SendChangesContext,
        syncEngine: CKSyncEngine
    ) async -> CKSyncEngine.RecordZoneChangeBatch? {
        guard engine === syncEngine, await hasAccess(), engine === syncEngine else { return nil }
        let scope = context.options.scope
        var changes: [CKSyncEngine.PendingRecordZoneChange] = []
        do {
            for change in syncEngine.state.pendingRecordZoneChanges where scope.contains(change) {
                let id: CKRecord.ID
                switch change { case .saveRecord(let value), .deleteRecord(let value): id = value; @unknown default: continue }
                guard let key = Self.key(in: id) else { continue }
                if try await local.isSyncEnabled(for: key, value: nil) { changes.append(change) }
                else { syncEngine.state.remove(pendingRecordZoneChanges: [change]) }
            }
        } catch { callbackFailure = error; return nil }
        guard !changes.isEmpty else { return nil }
        for change in changes {
            if case let .deleteRecord(id) = change, let key = Self.key(in: id) {
                do { sentVersions[id.recordName] = try metadata.outboxEntry(for: key)?.version }
                catch { callbackFailure = error; return nil }
            }
        }
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: changes) { [weak self] recordID in
            await self?.outgoingRecord(for: recordID, syncEngine: syncEngine)
        }
    }

    // MARK: Sending

    private func outgoingRecord(for recordID: CKRecord.ID, syncEngine: CKSyncEngine) async -> CKRecord? {
        guard let key = Self.key(in: recordID) else {
            syncEngine.state.remove(pendingRecordZoneChanges: [.saveRecord(recordID)])
            return nil
        }
        do {
            guard try await local.isSyncEnabled(for: key, value: nil) else { return nil }
            let entry = try metadata.outboxEntry(for: key)
            guard let value = try await local.value(for: key) else {
                // Deleted locally after the save was queued; the deletion
                // trigger already queued the matching delete.
                syncEngine.state.remove(pendingRecordZoneChanges: [.saveRecord(recordID)])
                return nil
            }
            guard try await local.isSyncEnabled(for: key, value: value) else { return nil }
            let cached = try metadata.systemFieldsRecord(for: key)
            let record = cached?.recordID == recordID ? cached!
                : CKRecord(recordType: key.entity.rawValue, recordID: recordID)
            CloudSyncRecordCoder.encode(value, modifiedAt: entry?.changedAt ?? .now, into: record)
            sentVersions[key.recordName] = entry?.version
            return record
        } catch {
            callbackFailure = error
            await report(.failed(Self.describe(error)))
            return nil
        }
    }

    private func handleSent(_ sent: CKSyncEngine.Event.SentRecordZoneChanges, syncEngine: CKSyncEngine) async throws {
        for record in sent.savedRecords {
            guard let key = Self.key(in: record.recordID) else { continue }
            try metadata.saveSystemFields(of: record)
            try metadata.completeOutbox(key, version: sentVersions.removeValue(forKey: key.recordName))
        }
        for recordID in sent.deletedRecordIDs {
            guard let key = Self.key(in: recordID) else { continue }
            try metadata.removeSystemFields(for: key)
            try metadata.completeOutbox(key, version: sentVersions.removeValue(forKey: key.recordName))
        }
        for (recordID, error) in sent.failedRecordDeletes {
            guard let key = Self.key(in: recordID) else { continue }
            Self.log(error, context: "delete")
            if error.code == .unknownItem {
                try metadata.removeSystemFields(for: key)
                try metadata.completeOutbox(key, version: sentVersions.removeValue(forKey: key.recordName))
            } else if !Self.isTransient(error) {
                await report(.failed(Self.describe(error)))
            }
        }
        for failure in sent.failedRecordSaves {
            let recordID = failure.record.recordID
            guard let key = Self.key(in: recordID) else { continue }
            sentVersions.removeValue(forKey: key.recordName)
            Self.log(failure.error, context: "save \(failure.record.recordType)")
            switch failure.error.code {
            case .serverRecordChanged:
                guard let serverRecord = failure.error.serverRecord,
                      serverRecord.recordID == recordID else { continue }
                let localChangedAt = try metadata.outboxEntry(for: key)?.changedAt ?? .distantPast
                try metadata.saveSystemFields(of: serverRecord)
                if localChangedAt > CloudSyncRecordCoder.modifiedAt(of: serverRecord) {
                    syncEngine.state.add(pendingRecordZoneChanges: [.saveRecord(recordID)])
                } else {
                    try await applyFetched(modifications: [serverRecord], deletions: [])
                }
            case .zoneNotFound:
                syncEngine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zoneID))])
                try metadata.removeSystemFields(for: key)
                syncEngine.state.add(pendingRecordZoneChanges: [.saveRecord(recordID)])
            case .unknownItem:
                // Deleted on another device, edited here: recreate it.
                try metadata.removeSystemFields(for: key)
                syncEngine.state.add(pendingRecordZoneChanges: [.saveRecord(recordID)])
            default:
                if !Self.isTransient(failure.error) {
                    await report(.failed(Self.describe(failure.error)))
                }
            }
        }
    }

    // MARK: Receiving

    private func applyFetched(modifications: [CKRecord], deletions: [CKRecord.ID]) async throws {
        var changes: [CloudSyncRemoteChange] = []
        var versions: [CloudSyncKey: Int] = [:]
        for record in modifications {
            guard let key = Self.key(in: record.recordID) else { continue }
            guard let value = try? CloudSyncRecordCoder.decode(record),
                  try await local.isSyncEnabled(for: key, value: value) else { continue }
            try metadata.saveSystemFields(of: record)
            let pending = try metadata.outboxEntry(for: key)
            if let pending, pending.changedAt > CloudSyncRecordCoder.modifiedAt(of: record) {
                continue // the newer local edit is uploaded instead
            }
            changes.append(.upsert(value))
            versions[key] = pending?.version ?? 0
        }
        for recordID in deletions {
            guard let key = Self.key(in: recordID) else { continue }
            guard try await local.isSyncEnabled(for: key, value: nil) else { continue }
            try metadata.removeSystemFields(for: key)
            try metadata.removeDeferred(key)
            let pending = try metadata.outboxEntry(for: key)
            if let pending, !pending.isDeletion, pending.changedAt > Date(timeIntervalSince1970: 0) {
                continue // edited here after the other device deleted it
            }
            changes.append(.delete(key))
            versions[key] = pending?.version ?? 0
        }
        guard !changes.isEmpty else { return }
        changes.sort { $0.key.entity.applyOrder < $1.key.entity.applyOrder }
        let deferred = try await local.apply(changes)
        for change in changes {
            let value: CloudSyncValue? = if case let .upsert(value) = change { value } else { nil }
            guard try await local.isSyncEnabled(for: change.key, value: value) else { continue }
            try metadata.completeOutbox(change.key, version: versions[change.key])
        }
        for query in deferred {
            try metadata.deferSavedQuery(query)
        }
        try await retryDeferred()
        await report(.remoteChangesApplied)
    }

    private func retryDeferred() async throws {
        var waiting: [CloudSyncSavedQuery] = []
        for query in try metadata.deferredSavedQueries() {
            let value = CloudSyncValue.savedQuery(query)
            if try await local.isSyncEnabled(for: value.key, value: value) { waiting.append(query) }
        }
        guard !waiting.isEmpty else { return }
        let stillWaiting = Set(try await local.apply(waiting.map { .upsert(.savedQuery($0)) }).map(\.id))
        for query in waiting where !stillWaiting.contains(query.id) {
            let value = CloudSyncValue.savedQuery(query)
            guard try await local.isSyncEnabled(for: value.key, value: value) else { continue }
            try metadata.removeDeferred(value.key)
        }
    }

    // MARK: Errors

    private static func isTransient(_ error: CKError) -> Bool {
        switch error.code {
        case .networkFailure, .networkUnavailable, .serviceUnavailable, .requestRateLimited,
             .zoneBusy, .operationCancelled, .notAuthenticated, .accountTemporarilyUnavailable:
            true
        default:
            false
        }
    }

    static func describe(_ error: any Error) -> String {
        guard let error = error as? CKError else { return error.localizedDescription }
        switch error.code {
        case .partialFailure:
            // Report the record-level cause, not the generic batch failure.
            let causes = (error.partialErrorsByItemID ?? [:]).values.compactMap { $0 as? CKError }
            if let cause = causes.first(where: { $0.code != .batchRequestFailed }) ?? causes.first {
                return describe(cause)
            }
            return CloudSyncCopy.current.failed(code: error.code.rawValue)
        case .notAuthenticated:
            return CloudSyncCopy.current.notSignedIn
        case .quotaExceeded:
            return CloudSyncCopy.current.quotaExceeded
        case .networkFailure, .networkUnavailable:
            return CloudSyncCopy.current.networkUnavailable
        case .serviceUnavailable, .requestRateLimited, .zoneBusy:
            return CloudSyncCopy.current.serviceUnavailable
        case .accountTemporarilyUnavailable:
            return CloudSyncCopy.current.accountUnavailable
        case .badContainer, .badDatabase, .missingEntitlement:
            return CloudSyncCopy.current.configurationError
        default:
            return CloudSyncCopy.current.failed(code: error.code.rawValue)
        }
    }

    /// CloudKit error codes are not personal data; log them publicly so
    /// failures can be diagnosed from the system log.
    private static func log(_ error: any Error, context: String) {
        guard let error = error as? CKError else {
            logger.error("\(context, privacy: .public): error code \((error as NSError).code, privacy: .public)")
            return
        }
        logger.error("\(context, privacy: .public): CKError \(error.code.rawValue, privacy: .public)")
        for (_, item) in error.partialErrorsByItemID ?? [:] {
            guard let item = item as? CKError else { continue }
            logger.error("\(context, privacy: .public) item: CKError \(item.code.rawValue, privacy: .public)")
        }
    }
}

/// CloudKit requires fetch/send requests to start outside its delegate's
/// task-local context. Keep this boundary shared by every sync entry point.
enum CloudSyncTaskBoundary {
    static func run<Value: Sendable>(
        _ operation: @escaping @Sendable () async throws -> Value
    ) async throws -> Value {
        let task = Task.detached(priority: Task.currentPriority) {
            try Task.checkCancellation()
            return try await operation()
        }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }
}
