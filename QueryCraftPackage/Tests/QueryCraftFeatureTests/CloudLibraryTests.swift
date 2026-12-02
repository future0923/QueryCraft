import Foundation
import GRDB
import Testing
#if os(iOS)
import QueryCraftMobileCore
@testable import QueryCraftMobileProof
#else
@testable import QueryCraftFeature
#endif

@MainActor struct CloudLibraryTests {
    @MainActor final class Device {
        let directory: URL
        let defaults: UserDefaults
        let suite: String
        let metadata: CloudSyncMetadataStore
        let options: CloudSyncOptions
        let transfer: DataTransferLibraryStore
        let content: CloudPortableContent
        let sync: CloudLibrarySync
        init() throws {
            suite = "CloudLibraryTests." + UUID().uuidString
            defaults = UserDefaults(suiteName: suite)!
            directory = FileManager.default.temporaryDirectory.appending(path: suite)
            metadata = try .standalone(at: directory.appending(path: "sync.sqlite"))
            options = CloudSyncOptions(defaults: defaults)
            transfer = DataTransferLibraryStore(url: directory.appending(path: "tasks.json"))
            content = CloudPortableContent(url: directory.appending(path: "content.json"))
            var adapters = transfer.cloudAdapters() + content.adapters()
            #if os(macOS)
            adapters += [ShellScriptStore(directory: directory).cloudAdapter()]
            #endif
            sync = CloudLibrarySync(metadata: metadata, options: options, adapters: adapters)
        }
        func clean() { try? metadata.writer.close(); defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: directory) }
        func acknowledge() throws { for entry in try metadata.outbox() { try metadata.completeOutbox(entry.key, version: entry.version) } }
        func values(at date: Date = .now) throws -> [CloudSyncConfiguration] {
            try metadata.configurations().map { .init(name: $0.key, payload: $0.value, modifiedAt: date) }
        }
        func receive(_ values: [CloudSyncConfiguration]) async throws {
            try await sync.apply(values)
            // Mirror the engine's version-aware acknowledgement, excluding newer local edits.
            for value in values {
                let key = CloudSyncKey(entity: .configuration, id: value.id)
                if let entry = try metadata.outboxEntry(for: key), entry.changedAt <= value.modifiedAt {
                    try metadata.completeOutbox(key, version: entry.version)
                }
            }
        }
    }
    func value<T: Encodable>(_ item: T, kind: CloudLibraryKind, id: UUID, date: Date = .now) throws -> CloudSyncConfiguration {
        .init(name: kind.name(id), payload: try CloudLibraryEnvelope.encode(CloudLibraryItem.encode(item).payload), modifiedAt: date)
    }
    func source(id: UUID = UUID(), connection: UUID = UUID(), sql: String = "SELECT 1", date: Date = .now) -> RecoverableDraft {
        .init(id: id, workspaceID: UUID(), connectionProfileID: connection, defaultDatabase: "business", sql: sql, createdAt: date, updatedAt: date)
    }

    @Test func upgradeRefetchesPreviouslyIgnoredRecordsOnceWithoutLosingEdits() throws {
        let d = try Device(); defer { d.clean() }
        let key = CloudSyncKey(entity: .snippet, id: UUID())
        try d.metadata.enqueue([key], deleted: true)
        try d.metadata.setState(Data([4]), for: CloudSyncMetadataStore.engineStateKey)
        let oldMirror = try value(TransferTaskFolder(name: "Already in cloud"), kind: .transferFolder, id: UUID())
        try d.metadata.rememberConfiguration(oldMirror)
        try d.metadata.preparePortableLibraries()
        #expect(try d.metadata.state(CloudSyncMetadataStore.engineStateKey) == nil)
        #expect(try d.metadata.outbox().map(\.key) == [key])
        #expect(try d.metadata.configurations()[oldMirror.name] == oldMirror.payload)
        try d.metadata.setState(Data([5]), for: CloudSyncMetadataStore.engineStateKey)
        try d.metadata.preparePortableLibraries()
        #expect(try d.metadata.state(CloudSyncMetadataStore.engineStateKey) == Data([5]))
    }

    @Test func backfillAndPerItemMergeDeletionWithoutEcho() async throws {
        let a = try Device(), b = try Device(); defer { a.clean(); b.clean() }
        let one = try a.transfer.save(id: nil, name: "Home", folderID: nil, configuration: .init())
        let two = try b.transfer.save(id: nil, name: "Work", folderID: nil, configuration: .init())
        try await a.sync.prepare(); try await b.sync.prepare()
        #expect(try a.metadata.outbox().allSatisfy { $0.changedAt.timeIntervalSince1970 == 0 })
        let av = try a.values(), bv = try b.values()
        try await a.receive(bv); try await b.receive(av)
        #expect(Set(a.transfer.library.tasks.map(\.id)) == [one, two])
        #expect(Set(b.transfer.library.tasks.map(\.id)) == [one, two])
        try a.acknowledge(); try b.acknowledge()
        try await a.sync.prepare(); try await b.sync.prepare()
        #expect(try a.metadata.outbox().isEmpty); #expect(try b.metadata.outbox().isEmpty)
        try a.transfer.update { $0.tasks.removeAll { $0.id == one } }
        try await a.sync.prepare()
        try await b.receive(a.values(at: .now.addingTimeInterval(1)))
        #expect(b.transfer.library.tasks.map(\.id) == [two])
        try b.acknowledge(); try await b.sync.prepare()
        #expect(try b.metadata.outbox().isEmpty)
    }

    @Test func missingParentsAreDurableAndDeletionWaitsForChildren() async throws {
        let d = try Device(); defer { d.clean() }
        let parent = TransferTaskFolder(name: "Parent"), child = TransferTaskFolder(name: "Child", parentID: parent.id)
        let task = SavedTransferTask(name: "Copy", folderID: child.id, configuration: .init())
        try await d.receive([value(task, kind: .transferTask, id: task.id)])
        #expect(d.transfer.library.tasks.isEmpty)
        try await d.sync.prepare() // a deferred remote task must not become a local tombstone
        #expect(try d.metadata.outbox().isEmpty)
        let restarted = CloudLibrarySync(metadata: d.metadata, options: d.options, adapters: d.transfer.cloudAdapters())
        try await restarted.apply([value(child, kind: .transferFolder, id: child.id), value(parent, kind: .transferFolder, id: parent.id)])
        #expect(d.transfer.library.tasks.map(\.id) == [task.id])
        func deletion(_ kind: CloudLibraryKind, _ id: UUID) throws -> CloudSyncConfiguration {
            .init(name: kind.name(id), payload: try CloudLibraryEnvelope.encode(nil), modifiedAt: .now.addingTimeInterval(1))
        }
        try await d.receive([deletion(.transferFolder, parent.id)])
        #expect(d.transfer.library.folders.count == 2)
        try await d.sync.prepare()
        try await d.receive([deletion(.transferFolder, child.id), deletion(.transferTask, task.id)])
        #expect(d.transfer.library.folders.isEmpty && d.transfer.library.tasks.isEmpty)
    }

    @Test func invalidFolderCycleIsReportedWithoutChangingTheLibrary() async throws {
        let d = try Device(); defer { d.clean() }
        var first = TransferTaskFolder(name: "First"), second = TransferTaskFolder(name: "Second")
        first.parentID = second.id; second.parentID = first.id
        await #expect(throws: (any Error).self) {
            try await d.sync.apply([value(first, kind: .transferFolder, id: first.id), value(second, kind: .transferFolder, id: second.id)])
        }
        #expect(d.transfer.library.folders.isEmpty)
    }

    @Test func duplicatePortableIDsAreReportedWithoutOverwrite() throws {
        let d = try Device(); defer { d.clean() }
        try d.content.collectDrafts([source()], origin: d.options.deviceID)
        var data = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: d.content.url)) as? [String: Any])
        let drafts = try #require(data["drafts"] as? [Any]); data["drafts"] = drafts + drafts
        let corrupt = try JSONSerialization.data(withJSONObject: data); try corrupt.write(to: d.content.url)
        let restored = CloudPortableContent(url: d.content.url)
        #expect(restored.error != nil)
        #expect(throws: (any Error).self) { try restored.collectDrafts([], origin: d.options.deviceID) }
        #expect(try Data(contentsOf: d.content.url) == corrupt)
    }

    @Test func sameNameConflictsConvergeAndKeepBothTasks() async throws {
        let a = try Device(), b = try Device(); defer { a.clean(); b.clean() }
        _ = try a.transfer.save(id: nil, name: "Daily", folderID: nil, configuration: .init())
        _ = try b.transfer.save(id: nil, name: "Daily", folderID: nil, configuration: .init())
        try await a.sync.prepare(); try await b.sync.prepare()
        let av = try a.values(), bv = try b.values()
        try await a.receive(bv); try await b.receive(av)
        #expect(a.transfer.library.tasks.count == 2)
        #expect(Dictionary(uniqueKeysWithValues: a.transfer.library.tasks.map { ($0.id, $0.name) }) == Dictionary(uniqueKeysWithValues: b.transfer.library.tasks.map { ($0.id, $0.name) }))
    }

    @Test func newestOfflineEditWinsAndBadLibraryIsPreserved() async throws {
        let d = try Device(); defer { d.clean() }
        let id = try d.transfer.save(id: nil, name: "First", folderID: nil, configuration: .init())
        try await d.sync.prepare(); try d.acknowledge()
        let old = try d.values(at: .distantPast)
        _ = try d.transfer.save(id: id, name: "Edited offline", folderID: nil, configuration: .init())
        try await d.receive(old)
        #expect(d.transfer.library.tasks.first?.name == "Edited offline")
        let bad = Data("not json".utf8); try bad.write(to: d.transfer.url)
        await #expect(throws: (any Error).self) { try await d.sync.prepare() }
        #expect(try Data(contentsOf: d.transfer.url) == bad)
    }

    @Test func optionalContentDefaultsOffAndIndependentDraftCopiesSurvive() async throws {
        let a = try Device(), b = try Device(); defer { a.clean(); b.clean() }
        #expect(!a.options.syncDrafts && !a.options.syncHistory)
        let doc = source()
        try a.content.collectDrafts([doc], origin: a.options.deviceID)
        try a.content.recordHistory("GET /_search", connectionID: doc.connectionProfileID)
        try await a.sync.prepare(); #expect(try a.metadata.outbox().isEmpty)
        a.options.syncDrafts = true; a.options.syncHistory = true
        try await a.sync.prepare()
        let outgoing = try a.values(at: .now.addingTimeInterval(1))
        try await b.sync.apply(outgoing)
        #expect(b.content.drafts.isEmpty && b.content.history.isEmpty)
        b.options.syncDrafts = true; b.options.syncHistory = true
        let local = source(id: doc.id, connection: doc.connectionProfileID, sql: "SELECT 2")
        try b.content.collectDrafts([local], origin: b.options.deviceID)
        try await b.receive(outgoing)
        #expect(b.content.drafts.count == 2)
        #expect(Set(b.content.drafts.map(\.sql)) == ["SELECT 1", "SELECT 2"])
        let remote = try #require(b.content.drafts.first { $0.origin == a.options.deviceID })
        try b.content.removeDraft(remote.id)
        try b.content.collectDrafts([local], origin: b.options.deviceID)
        #expect(b.content.drafts.count == 1)
        a.options.syncDrafts = false
        #expect(!a.sync.enabled(CloudLibraryKind.draft.name(remote.id)))
        #expect(try !a.metadata.outbox().isEmpty, "Turning off a scope must retain queued data")
    }

    @Test func dismissedLocalDraftStaysDismissedUntilContentChanges() throws {
        let d = try Device(); defer { d.clean() }
        var doc = source()
        try d.content.collectDrafts([doc], origin: d.options.deviceID)
        try d.content.removeDraft(try #require(d.content.drafts.first).id)
        doc = source(id: doc.id, connection: doc.connectionProfileID, date: .now.addingTimeInterval(100))
        try d.content.collectDrafts([doc], origin: d.options.deviceID)
        #expect(d.content.drafts.isEmpty)
        doc = source(id: doc.id, connection: doc.connectionProfileID, sql: "SELECT 3")
        try d.content.collectDrafts([doc], origin: d.options.deviceID)
        #expect(d.content.drafts.map(\.sql) == ["SELECT 3"])
        try d.content.collectDrafts([], origin: d.options.deviceID)
        #expect(d.content.drafts.isEmpty)
    }

    @Test func historyChunksReassembleAfterRestartAndRespectBudget() async throws {
        let a = try Device(), b = try Device(); defer { a.clean(); b.clean() }
        a.options.syncHistory = true; b.options.syncHistory = true
        let connection = UUID(), text = String(repeating: "汉", count: 340_000)
        try a.content.recordHistory(text, connectionID: connection)
        try await a.sync.prepare()
        let parts = try a.values()
        #expect(parts.count == 6)
        #expect(parts.allSatisfy { $0.payload.count <= 512 * 1024 })
        try await b.receive(Array(parts.dropLast()))
        #expect(b.content.history.isEmpty)
        try await b.receive([try #require(parts.last)])
        #expect(b.content.history.first?.text == text)
        #expect(CloudPortableContent(url: b.content.url).history.first?.text == text)
        try b.acknowledge(); try await b.sync.prepare(); #expect(try b.metadata.outbox().isEmpty)
        for i in 0..<55 { try a.content.recordHistory("GET /item/\(i)", connectionID: connection, date: .now.addingTimeInterval(Double(i + 1))) }
        #expect(a.content.history.count == 50)
        #expect(a.content.history.reduce(0) { $0 + $1.text.utf8.count } <= 1_048_576)
        #expect(!a.content.history.contains { $0.text == text })
    }

    #if os(macOS)
    @Test func shellBackfillAndRemoteUpdateInvalidateStaleEditorWithoutEcho() async throws {
        let a = try Device(), b = try Device(); defer { a.clean(); b.clean() }
        let store = ShellScriptStore(directory: a.directory), target = ShellScriptStore(directory: b.directory)
        let script = try store.create(name: "Diagnostic", description: "No automatic execution", script: "echo hello")
        try await a.sync.prepare(); try await b.receive(a.values(at: .now.addingTimeInterval(1)))
        let original = try #require(target.load().first)
        try await b.receive(a.values(at: .now.addingTimeInterval(1)))
        #expect(try target.load().first?.revision == original.revision, "A refetch must not invalidate an unchanged script editor")
        _ = try store.update(id: script.id, revision: script.revision, name: nil, description: nil, script: "echo changed")
        try await a.sync.prepare(); try await b.receive(a.values(at: .now.addingTimeInterval(2)))
        let changed = try #require(target.load().first)
        #expect(changed.script == "echo changed" && changed.revision > original.revision)
        #expect(throws: (any Error).self) { try target.remove(id: original.id, revision: original.revision) }
        try b.acknowledge(); try await b.sync.prepare(); #expect(try b.metadata.outbox().isEmpty)
    }

    @Test func viewPreferencesHaveAllowlistAndNoWriteEcho() throws {
        let d = try Device(); defer { d.clean() }
        let view = CloudViewPreferences(defaults: d.defaults)
        try view.capture(into: d.metadata); #expect(try d.metadata.outbox().isEmpty)
        d.defaults.set(false, forKey: "kafkaJSONTableEnabled")
        d.defaults.set("secret", forKey: "local.secret")
        #expect(try view.capture(into: d.metadata))
        #expect(try d.metadata.outbox().count == 1)
        #expect(!(try view.capture(into: d.metadata)))
        #expect(!(try view.apply(.init(name: "local.secret", payload: Data()))))
    }
    #endif
}
