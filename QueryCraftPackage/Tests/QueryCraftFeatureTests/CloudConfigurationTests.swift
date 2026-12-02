import CloudKit
import Foundation
import GRDB
import Testing
@testable import QueryCraftFeature

@MainActor
struct CloudConfigurationTests {
    @MainActor final class Device {
        let directory: URL
        let defaults: UserDefaults
        let suite: String
        let preferences: ApplicationPreferences
        let metadata: CloudSyncMetadataStore
        let policy: MCPPolicyStore
        let bridge: DesktopCloudConfigurationSync
        init() throws {
            suite = "CloudConfigurationTests." + UUID().uuidString
            defaults = UserDefaults(suiteName: suite)!
            preferences = ApplicationPreferences(userDefaults: defaults)
            directory = FileManager.default.temporaryDirectory.appending(path: suite)
            policy = MCPPolicyStore(directory: directory)
            let queue = try DatabaseQueue()
            try queue.write { try CloudSyncMetadataStore.createTables(in: $0) }
            metadata = CloudSyncMetadataStore(writer: queue)
            bridge = DesktopCloudConfigurationSync(metadata: metadata, preferences: preferences, policyStore: policy, viewDefaults: defaults)
            preferences.onCloudConfigurationChange = { [weak bridge] in try? bridge?.capturePreferences() }
        }
        func clean() {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        func acknowledge() throws {
            for entry in try metadata.outbox() { try metadata.completeOutbox(entry.key, version: entry.version) }
        }
        func values(at date: Date = .now) throws -> [CloudSyncConfiguration] {
            let active = try metadata.activeConfigurationNames()
            return try metadata.configurations().filter { active.contains($0.key) }.map { .init(name: $0.key, payload: $0.value, modifiedAt: date) }
        }
    }

    @Test func settingsRoundTripAndApplyLiveWithoutUploadEcho() throws {
        let home = try Device(), work = try Device()
        defer { home.clean(); work.clean() }
        try home.bridge.prepare(); try work.bridge.prepare()
        home.preferences.appearance = .light
        home.preferences.editorFontFamily = "Menlo"
        home.preferences.editorFontSize = 17
        home.preferences.queryTimeout = .seconds120
        home.preferences.tableDataPageSize = 500
        home.preferences.editorANSIQuoteConnections = ["first", "second"]
        home.preferences.dataExport.sqlInsertBatchSize = 2000
        home.defaults.set("/private/local/file", forKey: "StoreSkillParent.codex")
        home.defaults.set("secret", forKey: "not.a.preference")
        let outgoing = try home.values(at: .now.addingTimeInterval(10))
        #expect(outgoing.count == 7)
        #expect(!outgoing.contains { $0.name.contains("StoreSkill") || $0.name.contains("not.a.preference") })
        let zone = CKRecordZone.ID(zoneName: CloudSyncKey.zoneName)
        let received = try outgoing.map { value in
            let record = CKRecord(recordType: "Configuration", recordID: CloudSyncKey(entity: .configuration, id: value.id).recordID(zoneID: zone))
            CloudSyncRecordCoder.encode(.configuration(value), modifiedAt: value.modifiedAt, into: record)
            #expect(record["payload"] == nil)
            guard case let .configuration(decoded) = try CloudSyncRecordCoder.decode(record) else { throw TestError.invalid }
            #expect(decoded == value)
            return decoded
        }
        try work.bridge.apply(received); try work.acknowledge()
        #expect(work.preferences.appearance == .light)
        #expect(work.preferences.editorFontFamily == "Menlo")
        #expect(work.preferences.editorFontSize == 17)
        #expect(work.preferences.queryTimeout == .seconds120)
        #expect(work.preferences.tableDataPageSize == 500)
        #expect(work.preferences.dataExport.sqlInsertBatchSize == 2000)
        #expect(work.preferences.editorANSIQuoteConnections == ["first", "second"])
        try work.bridge.prepare(); try work.bridge.prepare()
        #expect(try work.metadata.outbox().isEmpty)
        #expect(ApplicationPreferences(userDefaults: work.defaults).editorFontSize == 17)
    }

    @Test func initialDefaultsLoseToCloudAndUnrelatedOfflineEditsSurvive() throws {
        let device = try Device(); defer { device.clean() }
        try device.bridge.prepare()
        #expect(try device.metadata.outbox().allSatisfy { $0.changedAt == Date(timeIntervalSince1970: 0) })
        #expect(try device.bridge.keys().isEmpty, "fresh defaults must not win migration on the other Mac")
        let initial = try device.metadata.configurations().map { CloudSyncConfiguration(name: $0.key, payload: $0.value, modifiedAt: .now) }
        let remoteAppearance = try #require(initial.first { $0.name.hasSuffix(".appearance") })
        let localFontName = "mac.preferences.v1.editorFontSize"
        try device.acknowledge()
        device.preferences.editorFontSize = 18
        let localEntry = try #require(try device.metadata.outbox().first { $0.key.id == CloudSyncConfiguration(name: localFontName, payload: Data()).id })
        var remoteFont = try #require(initial.first { $0.name == localFontName })
        remoteFont.modifiedAt = localEntry.changedAt.addingTimeInterval(-10)
        try device.bridge.apply([remoteAppearance, remoteFont])
        #expect(device.preferences.editorFontSize == 18)
        #expect(try device.metadata.outboxEntry(for: localEntry.key) == localEntry)
    }

    @Test func permissionsAcrossAllDriversPreserveMachineSecretsAndRevoke() throws {
        let home = try Device(), work = try Device()
        defer { home.clean(); work.clean() }
        let products: [DatabaseProduct] = [.mysql, .postgresql, .apacheDoris, .redis, .elasticsearch, .kafka, .milvus]
        let profiles = products.map { product in
            ConnectionProfile(id: UUID(), name: product.rawValue, groupID: nil, databaseType: product.databaseType,
                              databaseProduct: product, host: "fixture", port: 1234, username: "test", defaultDatabase: nil, tlsMode: .disabled,
                              storesCredential: false, createdAt: .now)
        }
        var source = MCPPolicy(); source.enabled = true
        source.connectionIDs = Set(profiles.map(\.id))
        for profile in profiles {
            source.connections[profile.id.uuidString] = .init(databases: ["selected"], mode: .dataWrite,
                                                              databaseModes: ["selected": .readOnly], databaseAccess: .selected)
        }
        source.disabledTools = ["drop_table", "delete_rows"]
        var destination = MCPPolicy(); destination.http.port = 5555
        let destinationToken = destination.http.token
        try home.policy.save(source); try work.policy.save(destination)
        try home.bridge.prepare(); try work.bridge.prepare()
        let sourceValues = try home.values(at: .now.addingTimeInterval(10))
        let text = sourceValues.map { String(decoding: $0.payload, as: UTF8.self) }.joined()
        #expect(!text.contains(source.http.token))
        #expect(!sourceValues.contains { $0.name.contains("http") || $0.name.contains("ssh") })
        try work.bridge.apply(sourceValues); try work.acknowledge()
        let copied = try work.policy.load()
        #expect(copied.http.token == destinationToken)
        #expect(copied.http.port == 5555)
        #expect(copied.disabledTools == source.disabledTools)
        for profile in profiles {
            #expect(copied.permits(profile))
            #expect(copied.connectionRule(profile).allowedDatabases == ["selected"])
            #expect(copied.effectiveMode(profile, database: "selected") == .readOnly)
            #expect(copied.effectiveMode(profile, database: nil) == .dataWrite)
        }
        source.connectionIDs.removeAll(); source.connections.removeAll()
        try home.policy.save(source); try home.bridge.prepare()
        try work.bridge.apply(home.values(at: .now.addingTimeInterval(20))); try work.acknowledge()
        let revoked = try work.policy.load()
        #expect(revoked.connectionIDs.isEmpty)
        #expect(revoked.connections.isEmpty)
        #expect(profiles.allSatisfy { !revoked.permits($0) })
        try work.bridge.prepare()
        #expect(try work.metadata.outbox().isEmpty)
    }

    @Test func openDraftKeepsUntouchedRemoteRevocations() throws {
        let id = UUID()
        var original = MCPPolicy(); original.enabled = true; original.connectionIDs = [id]
        var draft = original; draft.maximumRows = 2000; draft.http.port = 5555
        var remote = original; remote.connectionIDs = []; remote.disabledTools = ["dangerous"]
        let result = try MCPCloudConfiguration.rebase(draft: draft, original: original, latest: remote)
        #expect(result.connectionIDs.isEmpty)
        #expect(result.maximumRows == 2000)
        #expect(result.disabledTools == ["dangerous"])
        #expect(result.http.port == 5555)
    }

    @Test func invalidLimitsCannotReplacePolicyAndUnknownFieldsArePreserved() throws {
        let device = try Device(); defer { device.clean() }
        var policy = MCPPolicy(); policy.enabled = true
        try device.policy.save(policy); try device.bridge.prepare()
        let bad = CloudSyncConfiguration(name: "mac.mcp.v1.maximumRows", payload: Data("-1".utf8), modifiedAt: .distantFuture)
        #expect(throws: (any Error).self) { try device.bridge.apply([bad]) }
        #expect(try device.policy.load() == policy)
        let future = CloudSyncConfiguration(name: "mac.preferences.v2.future", payload: Data("true".utf8), modifiedAt: .now)
        try device.bridge.apply([future]); try device.acknowledge(); try device.bridge.prepare()
        #expect(try device.bridge.value(for: future.id)?.payload == future.payload)
        #expect(try device.metadata.outbox().isEmpty)
    }

    @Test func newGrantsAfterFirstCaptureUseRealEditTimesAndGroupRevocationsSync() throws {
        let home = try Device(), work = try Device()
        defer { home.clean(); work.clean() }
        try home.bridge.prepare(); try work.bridge.prepare()
        let group = UUID(), connection = UUID()
        var policy = try home.policy.load()
        policy.groupIDs = [group]; policy.groupModes[group.uuidString] = .fullAccess
        policy.connectionIDs = [connection]
        try home.policy.save(policy); try home.bridge.prepare()
        let entries = try home.metadata.outbox()
        #expect(entries.count == 2)
        #expect(entries.allSatisfy { $0.changedAt.timeIntervalSince1970 > 1_000_000 })
        try work.bridge.apply(home.values(at: .now.addingTimeInterval(10))); try work.acknowledge()
        #expect(try work.policy.load().groupIDs == [group])
        #expect(try work.policy.load().groupModes[group.uuidString] == .fullAccess)
        let original = try work.policy.load()
        var draft = original; draft.maximumRows = 2000
        policy.groupIDs = []; policy.groupModes = [:]
        try home.policy.save(policy); try home.bridge.prepare()
        try work.bridge.apply(home.values(at: .now.addingTimeInterval(20))); try work.acknowledge()
        let saved = try work.policy.saveSettings(draft, originalSSH: nil, sshProfiles: [], originalPolicy: original)
        #expect(saved.groupIDs.isEmpty)
        #expect(saved.groupModes.isEmpty)
        #expect(saved.maximumRows == 2000)
    }

    @Test func configurationRejectsMismatchedIdentity() throws {
        let key = CloudSyncKey(entity: .configuration, id: UUID())
        let record = CKRecord(recordType: "Configuration", recordID: key.recordID(zoneID: CloudSyncEngine.zoneID))
        record["name"] = "mac.mcp.v1.enabled" as NSString
        record.encryptedValues["payload"] = Data("true".utf8).base64EncodedString() as NSString
        #expect(throws: (any Error).self) { try CloudSyncRecordCoder.decode(record) }
    }

    enum TestError: Error { case invalid }
}
