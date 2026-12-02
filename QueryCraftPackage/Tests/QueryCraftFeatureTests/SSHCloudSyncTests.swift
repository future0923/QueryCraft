import CloudKit
import Foundation
import GRDB
import Testing
@testable import QueryCraftFeature

struct SSHCloudSyncTests {
    final class Device: Sendable {
        let directory: URL
        let metadata: CloudSyncMetadataStore
        let credentials = InMemoryCredentialStore()
        let bridge: SSHCloudSyncStore
        var store: SSHConnectionStore { .init(directory: directory) }
        var service: SSHConnectionService { .init(directory: directory, credentials: credentials) }
        init() throws {
            directory = FileManager.default.temporaryDirectory.appending(path: "SSHCloudSyncTests-" + UUID().uuidString)
            metadata = try .standalone(at: directory.appending(path: "sync.sqlite"))
            bridge = .init(directory: directory, metadata: metadata, credentials: credentials)
        }
        deinit { try? FileManager.default.removeItem(at: directory) }
        func acknowledge() throws {
            for entry in try metadata.outbox() { try metadata.completeOutbox(entry.key, version: entry.version) }
        }
        func receive(_ value: CloudSyncSSHConnection, at date: Date = .distantFuture) async throws {
            var remote = value; remote.modifiedAt = date
            try await bridge.apply([.upsert(.sshConnection(remote))])
            try acknowledge()
        }
    }
    private func profile(_ name: String = "server", jump: UUID? = nil) -> SSHConnection {
        .init(id: UUID(), name: name, host: name + ".example", port: 22, username: "deploy",
              hostFingerprint: "SHA256:" + Data(repeating: 7, count: 32).base64EncodedString().replacingOccurrences(of: "=", with: ""),
              privateKeyPath: nil, storesCredential: true, jumpConnectionID: jump)
    }

    @Test func existingAccountsBackfillAndMergeWithoutEchoOrPlaintextSecrets() async throws {
        let home = try Device(), work = try Device()
        let a = profile("home"), b = profile("work")
        try await home.service.save(a, original: nil, secret: "home-only-password", access: .execute)
        try await work.service.save(b, original: nil, secret: "work-only-password", access: .denied)
        // Existing engine state does not prevent newly supported SSH backfill.
        try home.metadata.setState(Data([1]), for: CloudSyncMetadataStore.engineStateKey)
        try await home.bridge.prepare(); try await work.bridge.prepare()
        #expect(try home.metadata.outbox().count == 1)
        #expect(try home.metadata.outbox().first?.changedAt == Date(timeIntervalSince1970: 0))
        let value = try #require(try await home.bridge.value(for: a.id))
        try await work.receive(value)
        #expect(Set(try work.store.load().map(\.id)) == [a.id, b.id])
        #expect(try await work.credentials.password(for: a.id) == "home-only-password")
        #expect(try MCPPolicyStore(directory: work.directory).load().ssh?.connectionIDs.contains(a.id) != true)
        try await work.bridge.prepare()
        #expect(try work.metadata.outbox().isEmpty)
        let state = try await work.metadata.writer.read { db in try Data.fetchAll(db, sql: "SELECT value FROM cloudSyncState") }
        #expect(!state.contains { String(decoding: $0, as: UTF8.self).contains("home-only-password") })
    }

    @Test func passwordOnlyEditsSurviveRestartAndDeletionDoesNotResurrect() async throws {
        let home = try Device(), work = try Device(), a = profile()
        try await home.service.save(a, original: nil, secret: "first", access: .connect)
        try await home.bridge.prepare(); try home.acknowledge()
        try await work.receive(#require(try await home.bridge.value(for: a.id)))
        try await home.service.save(a, original: a, secret: "changed-password", access: .connect)
        let restarted = SSHCloudSyncStore(directory: home.directory, metadata: home.metadata, credentials: home.credentials)
        try await restarted.prepare()
        #expect(try home.metadata.outbox().count == 1)
        #expect(try home.metadata.outbox().first!.changedAt.timeIntervalSince1970 > 0)
        try await work.receive(#require(try await restarted.value(for: a.id)))
        #expect(try await work.credentials.password(for: a.id) == "changed-password")
        try await home.service.remove(a); try await restarted.prepare()
        #expect(try home.metadata.outbox().first?.isDeletion == true)
        try await work.bridge.apply([.delete(.init(entity: .sshConnection, id: a.id))])
        #expect(try work.store.load().isEmpty)
        #expect(try await work.credentials.password(for: a.id) == nil)
        try await work.bridge.prepare()
        #expect(try work.metadata.outbox().isEmpty)
    }

    @Test func jumpHostsCanArriveOnLaterPagesAndSurviveRestart() async throws {
        let home = try Device(), work = try Device()
        let jump = profile("jump"), child = profile("app", jump: jump.id)
        try await home.service.save(jump, original: nil, secret: "jump-password", access: .denied)
        try await home.service.save(child, original: nil, secret: "child-password", access: .denied)
        try await home.bridge.prepare()
        try await work.receive(#require(try await home.bridge.value(for: child.id)))
        #expect(try work.store.load().isEmpty)
        let restarted = SSHCloudSyncStore(directory: work.directory, metadata: work.metadata, credentials: work.credentials)
        try await restarted.prepare()
        #expect(try work.metadata.outbox().isEmpty)
        var remote = try #require(try await home.bridge.value(for: jump.id)); remote.modifiedAt = .distantFuture
        try await restarted.apply([.upsert(.sshConnection(remote))])
        let result = try work.store.load()
        #expect(result.count == 2)
        #expect(try SSHConnectionStore.route(to: child, in: result) == [jump])
        try await restarted.prepare()
        #expect(try work.metadata.outbox().isEmpty)
        // Parent deletion is deferred while its child is still present.
        try await restarted.apply([.delete(.init(entity: .sshConnection, id: jump.id))])
        #expect(try work.store.load().count == 2)
        try await restarted.apply([.delete(.init(entity: .sshConnection, id: child.id))])
        #expect(try work.store.load().isEmpty)
    }

    @Test func privateKeysUseEncryptedFieldsAndDeviceLocalPrivateFiles() async throws {
        let home = try Device(), work = try Device()
        var a = profile()
        let keyData = Data("fixture-private-key-bytes".utf8)
        let source = home.directory.appending(path: "original-key")
        try keyData.write(to: source)
        a.privateKeyPath = source.path; a.authentication = .privateKey
        try await home.service.save(a, original: nil, secret: "key-passphrase", access: .denied)
        try await home.bridge.prepare()
        let value = try #require(try await home.bridge.value(for: a.id))
        #expect(!String(decoding: value.profile, as: UTF8.self).contains(source.path))
        let key = CloudSyncKey(entity: .sshConnection, id: a.id)
        let record = CKRecord(recordType: "SSHConnection", recordID: key.recordID(zoneID: CloudSyncEngine.zoneID))
        CloudSyncRecordCoder.encode(.sshConnection(value), modifiedAt: .distantFuture, into: record)
        #expect(record["profile"] == nil && record["secret"] == nil && record["privateKey"] == nil)
        guard case let .sshConnection(decoded) = try CloudSyncRecordCoder.decode(record) else { Issue.record("missing SSH record"); return }
        try await work.receive(decoded)
        let restored = try #require(try work.store.load().first)
        let path = try #require(restored.privateKeyPath)
        #expect(path.hasPrefix(work.directory.path + "/SSHKeys/"))
        #expect(try Data(contentsOf: URL(fileURLWithPath: path)) == keyData)
        #expect((try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? NSNumber)?.intValue == 0o600)
        #expect(try await work.credentials.password(for: a.id) == "key-passphrase")
        try await work.bridge.prepare()
        #expect(try work.metadata.outbox().isEmpty)
        let states = try await work.metadata.writer.read { db in try Data.fetchAll(db, sql: "SELECT value FROM cloudSyncState") }
        #expect(!states.contains { String(decoding: $0, as: UTF8.self).contains(keyData.base64EncodedString()) })
        // In-place key rotation is detected even though the profile is unchanged.
        try Data("rotated-key".utf8).write(to: source)
        try home.acknowledge(); try await home.bridge.prepare()
        #expect(try home.metadata.outbox().count == 1)
    }

    @Test func staleFetchCannotOverwriteNewLocalEditAndAgentSocketStaysLocal() async throws {
        let home = try Device(), work = try Device()
        var a = profile(); a.storesCredential = false; a.authentication = .agent; a.agentSocketPath = "/tmp/home-agent"
        try await home.service.save(a, original: nil, secret: nil, access: .denied)
        try await home.bridge.prepare()
        let initial = try #require(try await home.bridge.value(for: a.id))
        try await work.receive(initial)
        var local = try #require(try work.store.load().first)
        #expect(local.agentSocketPath == nil)
        let original = local
        local.name = "local-newer"; local.agentSocketPath = "/tmp/work-agent"
        try await work.service.save(local, original: original, secret: nil, access: .denied)
        try await work.receive(initial, at: Date(timeIntervalSince1970: 1))
        #expect(try work.store.load().first?.name == "local-newer")
        var newer = a; newer.name = "remote-newer"
        try await home.service.save(newer, original: a, secret: nil, access: .denied)
        try await work.receive(#require(try await home.bridge.value(for: a.id)))
        #expect(try work.store.load().first?.name == "remote-newer")
        #expect(try work.store.load().first?.agentSocketPath == "/tmp/work-agent")
    }

    @Test func missingSecretsAndUnreadableKeysRemainPendingUntilRestored() async throws {
        let device = try Device(), a = profile()
        try device.store.insert(a)
        try await device.bridge.prepare()
        await #expect(throws: (any Error).self) { _ = try await device.bridge.value(for: a.id) }
        #expect(try device.metadata.outbox().count == 1)
        try await device.credentials.save(password: "restored-password", for: a.id)
        #expect(try await device.bridge.value(for: a.id)?.secret == .value("restored-password"))
        var keyed = a; keyed.authentication = .privateKey; keyed.storesCredential = false
        keyed.privateKeyPath = device.directory.appending(path: "unavailable-key").path
        try await device.service.save(keyed, original: a, secret: nil, access: .denied)
        try await device.bridge.prepare()
        await #expect(throws: (any Error).self) { _ = try await device.bridge.value(for: a.id) }
        #expect(try device.metadata.outbox().count == 1)
        try Data("restored-key".utf8).write(to: URL(fileURLWithPath: keyed.privateKeyPath!))
        #expect(try await device.bridge.value(for: a.id)?.privateKey == .value(Data("restored-key".utf8).base64EncodedString()))
    }

    @Test func remoteIdentityMismatchCannotWriteCredentialsOrProfiles() async throws {
        let device = try Device(), a = profile()
        let value = CloudSyncSSHConnection(id: UUID(), profile: try JSONEncoder().encode(a), secret: .value("must-not-save"), privateKey: .none)
        await #expect(throws: (any Error).self) { try await device.receive(value) }
        #expect(try device.store.load().isEmpty)
        #expect(try await device.credentials.password(for: value.id) == nil)
    }

    @Test func newerLocalEditWinsRemoteDeletionAndRepeatedFetchIsIdempotent() async throws {
        let home = try Device(), work = try Device(), a = profile()
        try await home.service.save(a, original: nil, secret: "initial", access: .denied)
        try await home.bridge.prepare()
        let value = try #require(try await home.bridge.value(for: a.id))
        try await work.receive(value); try await work.receive(value)
        #expect(try work.store.load() == [a])
        try await work.bridge.prepare()
        #expect(try work.metadata.outbox().isEmpty)
        var changed = a; changed.name = "local change"
        try await work.service.save(changed, original: a, secret: nil, access: .denied)
        try await work.bridge.apply([.delete(.init(entity: .sshConnection, id: a.id))])
        #expect(try work.store.load() == [changed])
        #expect(try await work.credentials.password(for: a.id) == "initial")
        #expect(try work.metadata.outbox().first?.isDeletion == false)
    }

    @Test func interruptedReceiptRecoversWithoutUploadingRemoteDataAsALocalEdit() async throws {
        let home = try Device(), work = try Device(), a = profile()
        try await home.service.save(a, original: nil, secret: "fixture", access: .denied)
        try await home.bridge.prepare(); try await work.bridge.prepare()
        let value = try #require(try await home.bridge.value(for: a.id))
        try await work.metadata.writer.write { db in
            try db.execute(sql: """
                CREATE TRIGGER fail_receipt BEFORE INSERT ON cloudSyncState
                WHEN NEW.key LIKE 'ssh.mirror.v1.%'
                BEGIN SELECT RAISE(ABORT, 'fixture receipt failure'); END
                """)
        }
        await #expect(throws: (any Error).self) { try await work.receive(value) }
        #expect(try work.store.load() == [a])
        try await work.metadata.writer.write { db in try db.execute(sql: "DROP TRIGGER fail_receipt") }
        let restarted = SSHCloudSyncStore(directory: work.directory, metadata: work.metadata, credentials: work.credentials)
        try await restarted.prepare()
        #expect(try work.metadata.outbox().isEmpty)
        #expect(try await work.credentials.password(for: a.id) == "fixture")
    }

    @Test func offlineChangeTimeIsRetainedWhenSyncRunsLater() async throws {
        let device = try Device(), a = profile()
        try await device.service.save(a, original: nil, secret: "fixture", access: .denied)
        try await device.bridge.prepare(); try device.acknowledge()
        var updated = a; updated.name = "offline edit"
        try await device.service.save(updated, original: a, secret: nil, access: .denied)
        let editedAt = try #require(device.store.modificationDates()[a.id])
        try await Task.sleep(for: .milliseconds(20))
        try await device.bridge.prepare()
        #expect(try device.metadata.outbox().first?.changedAt == Date(timeIntervalSince1970: Double(CloudSyncMetadataStore.milliseconds(editedAt)) / 1000))
    }

    @Test func unavailableCredentialsNeverClearEncryptedServerFields() throws {
        let key = CloudSyncKey(entity: .sshConnection, id: UUID())
        let record = CKRecord(recordType: "SSHConnection", recordID: key.recordID(zoneID: CloudSyncEngine.zoneID))
        let value = CloudSyncSSHConnection(id: key.id, profile: Data("{}".utf8), secret: .value("retained"), privateKey: .value("a2V5"))
        CloudSyncRecordCoder.encode(.sshConnection(value), modifiedAt: .now, into: record)
        var unavailable = value; unavailable.secret = .unavailable; unavailable.privateKey = .unavailable
        CloudSyncRecordCoder.encode(.sshConnection(unavailable), modifiedAt: .now, into: record)
        #expect(record.encryptedValues["secret"] as? String == "retained")
        #expect(record.encryptedValues["privateKey"] as? String == "a2V5")
    }
}
