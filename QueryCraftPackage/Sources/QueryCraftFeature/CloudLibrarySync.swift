import Foundation
import GRDB

extension Notification.Name {
    static let cloudPortableDataChanged = Notification.Name("QueryCraftPortableDataChanged")
    static let cloudLibraryDidApply = Notification.Name("QueryCraftLibraryDidApply")
}

enum CloudLibraryKind: String, CaseIterable, Codable, Sendable {
    case shell, transferFolder, transferTask, draft, esHistory
    var prefix: String { "library.v1.\(rawValue)." }
    func name(_ id: UUID) -> String { prefix + id.uuidString }
    static func parse(_ name: String) -> (Self, UUID)? {
        for kind in allCases where name.hasPrefix(kind.prefix) {
            if let id = UUID(uuidString: String(name.dropFirst(kind.prefix.count))) { return (kind, id) }
        }
        return nil
    }
}

struct CloudLibraryEnvelope: Codable, Equatable {
    var version = 1
    var payload: Data?
    static func encode(_ payload: Data?) throws -> Data {
        let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
        let data = try encoder.encode(Self(payload: payload))
        guard data.count <= 512 * 1024 else { throw CocoaError(.fileWriteUnknown) }
        return data
    }
    static func decode(_ data: Data) throws -> Data? {
        let value = try JSONDecoder().decode(Self.self, from: data)
        guard value.version == 1 else { throw CocoaError(.fileReadCorruptFile) }
        return value.payload
    }
}

struct CloudLibraryItem: Sendable {
    let payload: Data
    var modifiedAt: Date? = nil
    static func encode<T: Encodable>(_ value: T, modifiedAt: Date? = nil) throws -> Self {
        let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
        return .init(payload: try encoder.encode(value), modifiedAt: modifiedAt)
    }
}

@MainActor
struct CloudLibraryAdapter {
    let kind: CloudLibraryKind
    let read: () async throws -> [UUID: CloudLibraryItem]
    /// false means a parent has not arrived yet. Never starts a task or query.
    let apply: (UUID, Data?) async throws -> Bool
}

/// Per-item encrypted Configuration records, with explicit tombstones. The same
/// reconciliation code is used on desktop and mobile; each platform supplies
/// adapters only for the libraries it actually supports.
@MainActor
final class CloudLibrarySync {
    let metadata: CloudSyncMetadataStore
    let options: CloudSyncOptions
    let adapters: [CloudLibraryAdapter]
    private static let pendingPrefix = "library.pending.v1."
    private struct Pending: Codable {
        let name: String
        let payload: Data
        let modifiedAt: Date
        let original: Data?
    }

    init(metadata: CloudSyncMetadataStore, options: CloudSyncOptions, adapters: [CloudLibraryAdapter]) {
        self.metadata = metadata; self.options = options; self.adapters = adapters
    }
    func owns(_ name: String) -> Bool {
        CloudLibraryKind.parse(name).map { kind, _ in adapters.contains { $0.kind == kind } } ?? false
    }
    func enabled(_ name: String) -> Bool {
        guard let (kind, _) = CloudLibraryKind.parse(name) else { return false }
        return adapters.contains { $0.kind == kind } && options.enabled(kind)
    }
    func name(for key: CloudSyncKey) throws -> String? {
        try metadata.configurationName(for: key.id)
    }
    func prepare() async throws {
        for adapter in adapters where options.enabled(adapter.kind) { try await capture(adapter) }
        try await drain()
    }
    private func waiting() throws -> [String: Pending] {
        try metadata.writer.read { db in
            let data = try Data.fetchAll(db, sql: "SELECT value FROM cloudSyncState WHERE key LIKE ?", arguments: [Self.pendingPrefix + "%"])
            return try Dictionary(uniqueKeysWithValues: data.map {
                let value = try JSONDecoder().decode(Pending.self, from: $0); return (value.name, value)
            })
        }
    }
    private func capture(_ adapter: CloudLibraryAdapter) async throws {
        let items = try await adapter.read()
        let known = try metadata.configurations().filter { $0.key.hasPrefix(adapter.kind.prefix) }
        let pending = try waiting().filter { $0.key.hasPrefix(adapter.kind.prefix) }
        let ids = Set(items.keys).union(known.keys.compactMap { CloudLibraryKind.parse($0)?.1 })
            .union(pending.keys.compactMap { CloudLibraryKind.parse($0)?.1 })
        // Initial capture covers the entire kind in one transaction. Otherwise
        // the second pre-existing item would incorrectly receive a new timestamp.
        var values: [String: Data] = [:]
        for id in ids {
            let name = adapter.kind.name(id), local = items[id]?.payload
            if let staged = pending[name] {
                let target = try CloudLibraryEnvelope.decode(staged.payload)
                if target == local {
                    try metadata.rememberConfiguration(.init(name: name, payload: staged.payload))
                    try metadata.setState(nil, for: Self.pendingPrefix + name)
                    continue
                }
                if staged.original == local { continue }
                try metadata.setState(nil, for: Self.pendingPrefix + name)
            }
            values[name] = try CloudLibraryEnvelope.encode(local)
        }
        try metadata.captureConfigurations(values, namespace: "library." + adapter.kind.rawValue,
            modificationDates: Dictionary(uniqueKeysWithValues: items.compactMap { id, item in
                item.modifiedAt.map { (adapter.kind.name(id), $0) }
            }))
    }
    func apply(_ values: [CloudSyncConfiguration]) async throws {
        let accepted = values.filter { owns($0.name) && enabled($0.name) }
        guard !accepted.isEmpty else { return }
        for adapter in adapters where options.enabled(adapter.kind) { try await capture(adapter) }
        for value in accepted {
            let key = CloudSyncKey(entity: .configuration, id: value.id)
            if let pending = try metadata.outboxEntry(for: key), pending.changedAt > value.modifiedAt { continue }
            guard let (kind, id) = CloudLibraryKind.parse(value.name), let adapter = adapters.first(where: { $0.kind == kind }) else { continue }
            _ = try CloudLibraryEnvelope.decode(value.payload)
            let original = try await adapter.read()[id]?.payload
            let pending = Pending(name: value.name, payload: value.payload, modifiedAt: value.modifiedAt, original: original)
            try metadata.setState(try JSONEncoder().encode(pending), for: Self.pendingPrefix + value.name)
        }
        try await drain()
    }
    private func validateFolderDependencies() async throws {
        guard options.enabled(CloudLibraryKind.transferFolder), let adapter = adapters.first(where: { $0.kind == .transferFolder }) else { return }
        var folders = try await adapter.read().mapValues { try JSONDecoder().decode(TransferTaskFolder.self, from: $0.payload) }
        for value in try waiting().values {
            guard let (kind, id) = CloudLibraryKind.parse(value.name), kind == .transferFolder,
                  let payload = try CloudLibraryEnvelope.decode(value.payload) else { continue }
            folders[id] = try JSONDecoder().decode(TransferTaskFolder.self, from: payload)
        }
        for folder in folders.values {
            var seen = Set<UUID>(), current: UUID? = folder.id
            while let id = current {
                guard seen.insert(id).inserted else { throw CocoaError(.fileReadCorruptFile) }
                current = folders[id]?.parentID
            }
        }
    }

    private func drain() async throws {
        var applied = false
        try await validateFolderDependencies()
        // Nested folders can arrive in any order or on separate fetch pages.
        for _ in 0..<128 {
            var progress = false
            let pending = try waiting().values.sorted { $0.name < $1.name }
            for value in pending where enabled(value.name) {
                guard let (kind, id) = CloudLibraryKind.parse(value.name), let adapter = adapters.first(where: { $0.kind == kind }) else { continue }
                let payload = try CloudLibraryEnvelope.decode(value.payload)
                let current = try await adapter.read()[id]?.payload
                if current != payload {
                    guard try await adapter.apply(id, payload) else { continue }
                }
                let installed = try await adapter.read()[id]?.payload
                try metadata.rememberConfiguration(.init(name: value.name, payload: CloudLibraryEnvelope.encode(installed)))
                try metadata.setState(nil, for: Self.pendingPrefix + value.name)
                progress = true; applied = true
            }
            if !progress { break }
        }
        if applied { NotificationCenter.default.post(name: .cloudLibraryDidApply, object: nil) }
    }
}
