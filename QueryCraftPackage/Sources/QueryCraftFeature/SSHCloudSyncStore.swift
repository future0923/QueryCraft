import CryptoKit
import Foundation
import GRDB

/// SSH owns a separate encrypted record type. Older clients and mobile clients
/// cannot mistake SSH accounts for database connections or persist their secrets
/// in the generic configuration mirror. Only non-secret snapshots live in SQLite.
actor SSHCloudSyncStore {
    let directory: URL
    let metadata: CloudSyncMetadataStore
    let credentials: any CredentialStore
    private static let mirrorPrefix = "ssh.mirror.v1."
    private static let pendingPrefix = "ssh.pending.v1."
    private static let maximumKeyBytes = 256 * 1024

    private struct Snapshot: Codable, Equatable {
        var profile: SSHConnection?
        var keyDigest: String?
        var credentialRevision: UUID?
    }
    private struct Pending: Codable {
        var profile: SSHConnection?
        var original: Snapshot
        var installed: Snapshot
    }

    init(directory: URL, metadata: CloudSyncMetadataStore, credentials: any CredentialStore) {
        self.directory = directory; self.metadata = metadata; self.credentials = credentials
    }
    private var store: SSHConnectionStore { .init(directory: directory) }
    private func lock() throws -> MCPComponentLock {
        try MCPComponentLock(directory: directory.appending(path: "SSHAccountOperations"))
    }
    private func encoded<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
        return try encoder.encode(value)
    }
    private func states<T: Decodable>(_ prefix: String, as: T.Type) throws -> [UUID: T] {
        try metadata.writer.read { db in
            let rows = try Row.fetchAll(db, sql: "SELECT key, value FROM cloudSyncState WHERE key LIKE ?", arguments: [prefix + "%"])
            return try Dictionary(uniqueKeysWithValues: rows.map { row in
                let name: String = row["key"]
                guard let id = UUID(uuidString: String(name.dropFirst(prefix.count))) else { throw MCPFailure("Invalid SSH sync state.") }
                return (id, try JSONDecoder().decode(T.self, from: row["value"] as Data))
            })
        }
    }
    private func snapshot(_ profile: SSHConnection?, revisions: [UUID: UUID], previous: Snapshot? = nil) -> Snapshot {
        guard let profile else { return Snapshot() }
        let digest = (try? keyBytes(profile)).map(Self.digest) ?? previous?.keyDigest
        return Snapshot(profile: profile, keyDigest: profile.authenticationMethod == .privateKey ? digest : nil,
                        credentialRevision: revisions[profile.id])
    }
    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    func prepare() async throws {
        let lease = try lock(); defer { withExtendedLifetime(lease) {} }
        try capture()
        try await removeDeletedCredentials()
        try applyPending()
    }

    /// Runs on every sync, not just initialMerge, so existing accounts are
    /// backfilled when upgrading an installation that already has sync enabled.
    private func capture() throws {
        let profiles = try store.load(), revisions = try store.credentialRevisions()
        let mirrors = try states(Self.mirrorPrefix, as: Snapshot.self)
        var pending = try states(Self.pendingPrefix, as: Pending.self)
        var current = Dictionary(uniqueKeysWithValues: profiles.map {
            ($0.id, snapshot($0, revisions: revisions, previous: mirrors[$0.id]))
        })
        for id in Set(mirrors.keys).union(pending.keys) where current[id] == nil { current[id] = Snapshot() }
        var updates: [UUID: Snapshot] = [:]
        for (id, value) in current {
            if let staged = pending[id] {
                // Recover a crash after the atomic profile replacement but
                // before its SQLite receipt. Do not echo that remote write.
                if staged.profile != nil, staged.installed == value {
                    try metadata.setState(try encoded(value), for: Self.mirrorPrefix + id.uuidString)
                    try metadata.setState(nil, for: Self.pendingPrefix + id.uuidString)
                    continue
                }
                if staged.original == value { continue } // waiting for another page's jump host
                try metadata.setState(nil, for: Self.pendingPrefix + id.uuidString)
                pending[id] = nil // a local edit supersedes the deferred remote value
            }
            if mirrors[id] != value { updates[id] = value }
        }
        let payloads = try updates.mapValues { try encoded($0) }
        var dates = try store.modificationDates()
        let fallbackDate = (try? FileManager.default.attributesOfItem(atPath: store.url.path)[.modificationDate] as? Date) ?? .now
        for (id, value) in updates {
            dates[id] = dates[id] ?? fallbackDate
            if mirrors[id]?.keyDigest != value.keyDigest, let path = value.profile?.privateKeyPath,
               let keyDate = try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date {
                dates[id] = max(dates[id] ?? keyDate, keyDate)
            }
        }
        let modificationDates = dates
        try metadata.writer.write { db in
            let initial = try Data.fetchOne(db, sql: "SELECT value FROM cloudSyncState WHERE key = 'ssh.initialized.v1'") == nil
            for (id, payload) in payloads {
                try db.execute(sql: "INSERT INTO cloudSyncState(key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value",
                               arguments: [Self.mirrorPrefix + id.uuidString, payload])
                try db.execute(sql: """
                    INSERT INTO cloudSyncOutbox(entity, entityID, deleted, changedAt, version) VALUES (?, ?, ?, ?, 1)
                    ON CONFLICT(entity, entityID) DO UPDATE SET deleted = excluded.deleted,
                        changedAt = excluded.changedAt, version = cloudSyncOutbox.version + 1
                    """, arguments: [CloudSyncEntity.sshConnection.rawValue, id, updates[id]?.profile == nil,
                                      CloudSyncMetadataStore.milliseconds(initial ? Date(timeIntervalSince1970: 0) : modificationDates[id] ?? .now)])
            }
            try db.execute(sql: "INSERT OR IGNORE INTO cloudSyncState(key, value) VALUES ('ssh.initialized.v1', ?)", arguments: [Data()])
        }
    }

    func allKeys() throws -> [CloudSyncKey] {
        let local = Set(try store.load().map(\.id))
        let pending = try states(Self.pendingPrefix, as: Pending.self)
        return local.union(pending.compactMap { $0.value.profile == nil ? nil : $0.key })
            .map { .init(entity: .sshConnection, id: $0) }
    }

    func value(for id: UUID) async throws -> CloudSyncSSHConnection? {
        let lease = try lock(); defer { withExtendedLifetime(lease) {} }
        try capture()
        guard var profile = try store.load().first(where: { $0.id == id }) else { return nil }
        let secret: CloudSyncSecret
        if profile.storesCredential {
            guard let password = try await credentials.password(for: id) else {
                throw MCPFailure(AppCopy.current.text("SSH 密码暂时不可用，请在连接设置中重新保存后同步。",
                    "The SSH password is unavailable. Save it again in connection settings, then sync."), code: .credentialUnavailable)
            }
            secret = .value(password)
        } else { secret = .none }
        let privateKey: CloudSyncSecret
        if profile.authenticationMethod == .privateKey {
            privateKey = .value(try keyBytes(profile).base64EncodedString())
            // A cloud path must never be used to open or overwrite a local file.
            profile.privateKeyPath = "/QueryCraft/iCloud/private-key"
        } else { privateKey = .none }
        profile.agentSocketPath = nil
        return .init(id: id, profile: try encoded(profile), secret: secret, privateKey: privateKey)
    }

    func apply(_ changes: [CloudSyncRemoteChange]) async throws {
        let relevant = changes.filter { $0.key.entity == .sshConnection }
        guard !relevant.isEmpty else { return }
        let lease = try lock(); defer { withExtendedLifetime(lease) {} }
        try capture() // include edits made while CloudKit was fetching
        let originals = try store.load(), revisions = try store.credentialRevisions()
        let mirrors = try states(Self.mirrorPrefix, as: Snapshot.self)
        for change in relevant {
            let id = change.key.id, existing = originals.first { $0.id == id }
            let pending = try metadata.outboxEntry(for: change.key)
            let profile: SSHConnection?
            switch change {
            case let .upsert(.sshConnection(value)):
                if let pending, pending.changedAt > value.modifiedAt { continue }
                var received = try JSONDecoder().decode(SSHConnection.self, from: value.profile)
                guard received.id == id else { throw MCPFailure("Invalid SSH sync identity.") }
                try received.validate()
                if received.authenticationMethod == .privateKey {
                    if case let .value(base64) = value.privateKey {
                        guard let data = Data(base64Encoded: base64), !data.isEmpty, data.count <= Self.maximumKeyBytes else {
                            throw MCPFailure("Invalid synced SSH private key.")
                        }
                        received.privateKeyPath = try saveKey(data, id: id).path
                    } else {
                        received.privateKeyPath = existing?.authenticationMethod == .privateKey ? existing?.privateKeyPath
                            : directory.appending(path: "SSHKeys/\(id.uuidString)/missing-key").path
                    }
                }
                received.agentSocketPath = received.authenticationMethod == .agent ? existing?.agentSocketPath : nil
                if received.storesCredential {
                    if case let .value(password) = value.secret {
                        guard !password.contains("\0"), password.utf8.count <= 65_536 else { throw MCPFailure("Invalid synced SSH credential.") }
                        try await credentials.save(password: password, for: id)
                    }
                } else if existing?.storesCredential == true { try await credentials.delete(for: id) }
                profile = received
            case .delete:
                if let pending, !pending.isDeletion, pending.changedAt.timeIntervalSince1970 > 0 { continue }
                profile = nil
            default: continue
            }
            // Credentials are already in the vault; pending route state contains
            // only profiles and paths, never passwords or private-key bytes.
            let staged = Pending(profile: profile, original: snapshot(existing, revisions: revisions, previous: mirrors[id]),
                                 installed: snapshot(profile, revisions: revisions))
            try metadata.setState(try encoded(staged), for: Self.pendingPrefix + id.uuidString)
        }
        try await removeDeletedCredentials()
        try applyPending()
    }

    private func removeDeletedCredentials() async throws {
        for (id, value) in try states(Self.pendingPrefix, as: Pending.self) where value.profile == nil {
            try await credentials.delete(for: id)
            // Revocation stays device local. Deleting an account must remove old
            // grants so recreating the same ID cannot inherit shell execution.
            try MCPPolicyStore(directory: directory).update { SSHAccess.denied.apply(id: id, to: &$0) }
        }
    }

    /// CloudKit can split jump chains across pages and deliver children first.
    /// Keep those records durably staged until a valid graph can be installed.
    private func applyPending() throws {
        let pending = try states(Self.pendingPrefix, as: Pending.self)
        guard !pending.isEmpty else { return }
        let originals = try store.load()
        var active = Set(pending.keys)
        func candidate() -> [SSHConnection] {
            var result = originals.filter { !active.contains($0.id) }
            result += active.sorted { $0.uuidString < $1.uuidString }.compactMap { pending[$0]?.profile }
            return result
        }
        while !active.isEmpty {
            let proposed = candidate()
            let invalid = proposed.filter { (try? SSHConnectionStore.route(to: $0, in: proposed)) == nil }
            if invalid.isEmpty { break }
            let before = active
            for profile in invalid { active.remove(profile.id) }
            // A still-present dependent prevents its jump host's deletion.
            for id in active where pending[id]?.profile == nil { active.remove(id) }
            if before == active { break }
        }
        guard !active.isEmpty else { return }
        let profiles = candidate()
        try SSHConnectionStore.validateRoutes(profiles)
        if profiles != originals { try store.applyCloudProfiles(profiles, expecting: originals) }
        let revisions = try store.credentialRevisions()
        for id in active {
            let state = snapshot(profiles.first { $0.id == id }, revisions: revisions)
            try metadata.setState(try encoded(state), for: Self.mirrorPrefix + id.uuidString)
            try metadata.setState(nil, for: Self.pendingPrefix + id.uuidString)
        }
        if profiles != originals {
            NotificationCenter.default.post(name: SSHConnectionService.settingsChanged, object: directory.path)
        }
    }

    private func keyBytes(_ profile: SSHConnection) throws -> Data {
        guard let path = profile.privateKeyPath else { throw MCPFailure("SSH private key is not selected.") }
        let access = try LocalFileAuthorization.shared.access(path: path)
        return try withExtendedLifetime(access) {
            let file = try FileHandle(forReadingFrom: URL(fileURLWithPath: path)); defer { try? file.close() }
            let data = try file.read(upToCount: Self.maximumKeyBytes + 1) ?? Data()
            guard !data.isEmpty, data.count <= Self.maximumKeyBytes else { throw MCPFailure("SSH private key exceeds the sync size limit.") }
            return data
        }
    }
    private func saveKey(_ data: Data, id: UUID) throws -> URL {
        let root = directory.appending(path: "SSHKeys")
        let folder = root.appending(path: id.uuidString)
        for component in [root, folder] {
            try FileManager.default.createDirectory(at: component, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            var info = stat()
            guard lstat(component.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
                  info.st_uid == geteuid(), info.st_mode & 0o077 == 0 else {
                throw MCPFailure("Synced SSH keys require a private local directory.")
            }
        }
        let target = folder.appending(path: Self.digest(data))
        // Atomic private-file creation: never follow a received path or replace
        // a user's original ~/.ssh file, including when credentials rotate.
        let temporary = folder.appending(path: UUID().uuidString)
        let fd = open(temporary.path, O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw MCPFailure("Cannot save synced SSH key.") }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close(); try? FileManager.default.removeItem(at: temporary) }
        try file.write(contentsOf: data); try file.synchronize()
        guard rename(temporary.path, target.path) == 0 else { throw MCPFailure("Cannot activate synced SSH key.") }
        return target
    }
}
