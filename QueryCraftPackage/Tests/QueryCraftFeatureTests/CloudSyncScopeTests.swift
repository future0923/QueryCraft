import CloudKit
import Foundation
import GRDB
import Testing
#if os(iOS)
import QueryCraftMobileCore
@testable import QueryCraftMobileProof
#else
import AppKit
import SwiftUI
@testable import QueryCraftFeature
#endif

@MainActor struct CloudSyncScopeTests {
    @Test func developmentRecordNamesAreRejectedByOldAndNewProductionClients() {
        let id = UUID()
        let production = "Connection." + id.uuidString
        let development = "Dev." + production
        #expect(CloudSyncKey(recordName: development, bundleIdentifier: "io.github.future0923.QueryCraft") == nil)
        #expect(CloudSyncKey(recordName: production, bundleIdentifier: "io.github.future0923.QueryCraft.Dev") == nil)
        #expect(CloudSyncKey(recordName: development, bundleIdentifier: "io.github.future0923.QueryCraft.SyncDev")?.id == id)
        #expect(CloudSyncKey(recordName: production, bundleIdentifier: "io.github.future0923.QueryCraft.Mobile")?.id == id)
        // The shipped decoder uses the first component as its entity type.
        #expect(CloudSyncEntity(rawValue: String(development.split(separator: ".", maxSplits: 1)[0])) == nil)
    }
    @Test func developmentCloudZoneNeverUsesProductionIdentity() {
        for identity in ["io.github.future0923.QueryCraft", "io.github.future0923.QueryCraft.Mobile"] {
            #expect(CloudSyncKey.zoneName(bundleIdentifier: identity) == "QueryCraft")
        }
        for identity in [nil, "io.github.future0923.QueryCraft.Dev", "io.github.future0923.QueryCraft.MobileProof",
                         "io.github.future0923.QueryCraft.SyncDev", "unknown"] {
            #expect(CloudSyncKey.zoneName(bundleIdentifier: identity) == "QueryCraftDevelopment")
        }
    }

    @Test func foreignCloudZoneCannotMatchLocalRecordOrDeletion() {
        let key = CloudSyncKey(entity: .connection, id: UUID())
        #expect(CloudSyncEngine.key(in: key.recordID(zoneID: CloudSyncEngine.zoneID)) == key)
        let foreignZone = CKRecordZone.ID(zoneName: CloudSyncKey.zoneName + "-foreign")
        #expect(CloudSyncEngine.key(in: key.recordID(zoneID: foreignZone)) == nil)
        let foreignOwner = CKRecordZone.ID(zoneName: CloudSyncKey.zoneName, ownerName: "another-owner")
        #expect(CloudSyncEngine.key(in: key.recordID(zoneID: foreignOwner)) == nil)
    }


    private struct InitialUploadStore: CloudSyncLocalStore {
        let keys: [CloudSyncKey]
        let enabled: Set<CloudSyncKey>
        func allKeys() async throws -> [CloudSyncKey] { keys }
        func isSyncEnabled(for key: CloudSyncKey, value: CloudSyncValue?) async throws -> Bool { enabled.contains(key) }
        func value(for key: CloudSyncKey) async throws -> CloudSyncValue? { nil }
        func apply(_ changes: [CloudSyncRemoteChange]) async throws -> [CloudSyncSavedQuery] { [] }
    }

    @Test(arguments: [0.0, 12345.0])
    func refetchOnlyQueuesEnabledCategoriesAndPreservesUnsentChanges(timestamp: Double) async throws {
        let d = try CloudLibraryTests.Device(); defer { d.clean() }
        let enabled = CloudSyncKey(entity: .snippet, id: UUID())
        let disabledClean = CloudSyncKey(entity: .configuration, id: UUID())
        let disabledEdited = CloudSyncKey(entity: .configuration, id: UUID())
        let keys = [enabled, disabledClean, disabledEdited]
        try d.metadata.enqueue([disabledEdited], deleted: true, changedAt: Date(timeIntervalSince1970: 50000))
        let original = try d.metadata.outboxEntry(for: disabledEdited)
        let date = Date(timeIntervalSince1970: timestamp)
        try await InitialUploadStore(keys: keys, enabled: [enabled]).enqueueInitialChanges(in: d.metadata, changedAt: date)
        #expect(try d.metadata.outboxEntry(for: disabledClean) == nil)
        #expect(try d.metadata.outboxEntry(for: disabledEdited) == original)
        #expect(try d.metadata.outboxEntry(for: enabled)?.changedAt == date)
        try await InitialUploadStore(keys: keys, enabled: Set(keys)).enqueueInitialChanges(in: d.metadata, changedAt: date)
        #expect(try d.metadata.outboxEntry(for: disabledClean)?.changedAt == date)
        #expect(try d.metadata.outboxEntry(for: disabledEdited) == original)
    }

    func settings(_ body: @MainActor (CloudSyncOptions, UserDefaults) async throws -> Void) async throws {
        let name = "CloudSyncScopeTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        try await body(CloudSyncOptions(defaults: defaults), defaults)
    }
    @Test func migrationKeepsExistingSelectionsAndChangesAreDeviceLocal() async throws {
        try await settings { options, defaults in
            #expect(options.selectedCount == CloudSyncScope.available.count - 2)
            var changes = 0
            options.onScopeChange = { changes += 1 }
            options.setEnabled(false, for: .connections)
            options.setEnabled(false, for: .connections)
            options.syncDrafts = true
            #expect(changes == 2)
            #expect(defaults.bool(forKey: CloudSyncOptions.needsRefetchKey))
            let restored = CloudSyncOptions(defaults: defaults)
            #expect(!restored.enabled(CloudSyncScope.connections) && restored.syncDrafts)
            #expect(restored.deviceID == options.deviceID)
            let legacyName = "CloudSyncScopeTests.legacy." + UUID().uuidString
            let legacy = UserDefaults(suiteName: legacyName)!
            defer { legacy.removePersistentDomain(forName: legacyName) }
            legacy.set(true, forKey: "cloudSync.includeHistory")
            #expect(CloudSyncOptions(defaults: legacy).syncHistory)
            #expect(CloudSyncOptions(defaults: legacy).enabled(CloudSyncScope.connections))
        }
    }
    @Test func everyRecordMapsToItsVisibleScopeAndUnknownRecordsStayUntouched() async throws {
        try await settings { options, _ in
            let entities: [(CloudSyncEntity, CloudSyncScope)] = [(.connection, .connections), (.connectionGroup, .connections), (.savedQuery, .connections), (.snippet, .snippets), (.sshConnection, .ssh)]
            for (entity, scope) in entities {
                let key = CloudSyncKey(entity: entity, id: UUID())
                options.setEnabled(false, for: scope); #expect(!options.allows(key))
                options.setEnabled(true, for: scope); #expect(options.allows(key) == scope.available)
            }
            let config: [(String, CloudSyncScope)] = [
                (CloudLibraryKind.shell.name(UUID()), .shell),
                (CloudLibraryKind.transferFolder.name(UUID()), .transfer),
                (CloudLibraryKind.transferTask.name(UUID()), .transfer),
                (CloudLibraryKind.draft.name(UUID()), .drafts),
                (CloudLibraryKind.esHistory.name(UUID()), .history),
                ("mac.preferences.v1.appearance", .preferences),
                ("mobile.preferences.v1.showsColumnDetails", .preferences),
                ("mac.view.v1.kafkaJSONTableEnabled", .preferences),
                ("mac.mcp.v1.enabled", .mcp)
            ]
            for (name, scope) in config {
                let key = CloudSyncKey(entity: .configuration, id: UUID())
                options.setEnabled(false, for: scope); #expect(!options.allows(key, configurationName: name))
                options.setEnabled(true, for: scope); #expect(options.allows(key, configurationName: name) == scope.available)
            }
            #expect(!options.allows(.init(entity: .configuration, id: UUID()), configurationName: "future.unknown"))
            #expect(!options.allows(.init(entity: .configuration, id: UUID())))
        }
    }
    @Test func disablingLibraryPreservesPendingItemsAndRemoteUpdatesUntilReenabled() async throws {
        let d = try CloudLibraryTests.Device(); defer { d.clean() }
        let id = try d.transfer.save(id: nil, name: "Local", folderID: nil, configuration: .init())
        try await d.sync.prepare()
        let queued = try d.metadata.outbox()
        let remote = SavedTransferTask(id: id, name: "Remote", configuration: .init())
        let value = try CloudLibraryTests().value(remote, kind: .transferTask, id: id, date: .now.addingTimeInterval(2))
        d.options.setEnabled(false, for: .transfer)
        try await d.sync.apply([value]); try await d.sync.prepare()
        #expect(d.transfer.library.tasks.first?.name == "Local")
        #expect(try d.metadata.outbox() == queued)
        d.options.setEnabled(true, for: .transfer)
        try await d.receive([value])
        #expect(d.transfer.library.tasks.first?.name == "Remote")
        try d.acknowledge(); try await d.sync.prepare()
        #expect(try d.metadata.outbox().isEmpty)
    }
    @Test func disabledLibraryDoesNotBlockOtherScopesWithItsCorruptFile() async throws {
        let d = try CloudLibraryTests.Device(); defer { d.clean() }
        try Data("invalid".utf8).write(to: d.transfer.url)
        d.options.setEnabled(false, for: .transfer)
        try await d.sync.prepare()
        #expect(try d.metadata.outbox().isEmpty)
        #expect(try String(contentsOf: d.transfer.url, encoding: .utf8) == "invalid")
    }
    #if os(macOS)
    @Test func scopeSheetKeepsAllCategoriesScrollableInCompactMacWindow() async throws {
        try await settings { options, _ in
            _ = NSApplication.shared
            let root = URL.temporaryDirectory.appending(path: "QueryCraftSyncScopePreview")
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            for dark in [false, true] {
                let host = NSHostingView(rootView: CloudSyncScopeView(options: options)
                    .environment(\.colorScheme, dark ? .dark : .light))
                let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 520, height: 620),
                    styleMask: .borderless, backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                window.contentView = host
                defer { window.close() }
                try await Task.sleep(for: .milliseconds(150))
                host.layoutSubtreeIfNeeded()
                @MainActor func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
                #expect(descendants(host).contains { $0 is NSScrollView })
                #expect(host.bounds.width == 520 && host.bounds.height == 620)
                let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: bitmap)
                let png = try #require(bitmap.representation(using: .png, properties: [:]))
                try png.write(to: root.appending(path: dark ? "scopes-dark.png" : "scopes-light.png"))
            }
        }
    }
    @Test func desktopStoreSkipsIncomingUpsertsAndDeletesWhenConnectionScopeIsOff() async throws {
        try await settings { options, _ in
            let db = SQLiteApplicationDatabase(databaseURL: nil)
            let metadata = try await db.cloudSyncMetadataStore()
            let profile = ConnectionProfile(id: UUID(), name: "Keep", groupID: nil, databaseType: .mysql, host: "fixture.invalid", port: 3306, username: "test", defaultDatabase: nil, tlsMode: .required, storesCredential: false, createdAt: .now)
            try await db.write { try profile.insert($0) }
            let store = DesktopCloudSyncStore(database: db, metadata: metadata, credentials: InMemoryCredentialStore(), snippets: { SQLSnippetStore.shared }, options: options)
            options.setEnabled(false, for: .connections)
            _ = try await store.apply([.delete(.init(entity: .connection, id: profile.id))])
            #expect(try await db.read { try ConnectionProfile.exists($0, key: profile.id) })
            #expect(try await store.value(for: .init(entity: .connection, id: profile.id)) == nil)
            #expect(try !metadata.outbox().isEmpty)
            options.setEnabled(true, for: .connections)
            #expect(try await store.value(for: .init(entity: .connection, id: profile.id)) != nil)
        }
    }
    @Test func desktopPreferencesAndMCPHaveIndependentScopes() async throws {
        let d = try CloudConfigurationTests.Device(); defer { d.clean() }
        let options = CloudSyncOptions(defaults: d.defaults)
        let bridge = DesktopCloudConfigurationSync(metadata: d.metadata, preferences: d.preferences, policyStore: d.policy, viewDefaults: d.defaults, options: options)
        try bridge.prepare(); try d.acknowledge()
        options.setEnabled(false, for: .preferences)
        let value = CloudSyncConfiguration(name: "mac.preferences.v1.appearance", payload: Data("\"dark\"".utf8), modifiedAt: .now.addingTimeInterval(2))
        try bridge.apply([value]); #expect(d.preferences.appearance == .system)
        #expect(options.allows(.init(entity: .configuration, id: UUID()), configurationName: "mac.mcp.v1.enabled"))
        options.setEnabled(true, for: .preferences); options.setEnabled(false, for: .mcp)
        try bridge.apply([value]); #expect(d.preferences.appearance == .dark)
        #expect(!options.allows(.init(entity: .configuration, id: UUID()), configurationName: "mac.mcp.v1.enabled"))
    }
    #endif
}
