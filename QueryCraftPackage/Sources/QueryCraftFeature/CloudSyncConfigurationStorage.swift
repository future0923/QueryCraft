import Foundation
import GRDB

extension CloudSyncMetadataStore {
    /// Older clients advanced the CloudKit cursor while ignoring these fields.
    /// Fetch them again once before the new adapters can upload local snapshots.
    func preparePortableLibraries() throws {
        try writer.write { db in
            let marker = "portableLibraries.v1"
            guard try Data.fetchOne(db, sql: "SELECT value FROM cloudSyncState WHERE key = ?", arguments: [marker]) == nil else { return }
            try db.execute(sql: "DELETE FROM cloudSyncState WHERE key = ?", arguments: [Self.engineStateKey])
            try db.execute(sql: "INSERT INTO cloudSyncState(key, value) VALUES (?, ?)", arguments: [marker, Data([1])])
        }
    }

    private static let configurationPrefix = "configuration.v1."

    func configurationName(for id: UUID) throws -> String? {
        let names = try writer.read { db in
            try String.fetchAll(db, sql: "SELECT key FROM cloudSyncState WHERE key LIKE 'configuration.v1.%'")
        }
        return names.lazy.map { String($0.dropFirst(Self.configurationPrefix.count)) }
            .first { CloudSyncConfiguration(name: $0, payload: Data()).id == id }
    }

    func configurations() throws -> [String: Data] {
        try writer.read { db in
            let rows = try Row.fetchAll(db, sql: "SELECT key, value FROM cloudSyncState WHERE key LIKE 'configuration.v1.%'")
            return Dictionary(uniqueKeysWithValues: rows.map { row in
                let key: String = row["key"]
                return (String(key.dropFirst(Self.configurationPrefix.count)), row["value"] as Data)
            })
        }
    }

    /// The mirror and outbox change together. First-seen settings use epoch so
    /// a newly installed Mac's defaults cannot replace existing cloud settings.
    func captureConfigurations(_ values: [String: Data], defaults: [String: Data] = [:], namespace: String, changedAt: Date = .now, modificationDates: [String: Date] = [:]) throws {
        try writer.write { db in
            let initializedKey = "configuration.initialized.v1." + namespace
            let initial = try Data.fetchOne(db, sql: "SELECT value FROM cloudSyncState WHERE key = ?", arguments: [initializedKey]) == nil
            for (name, payload) in values {
                let stateKey = Self.configurationPrefix + name
                let previous = try Data.fetchOne(db, sql: "SELECT value FROM cloudSyncState WHERE key = ?", arguments: [stateKey])
                guard previous != payload else { continue }
                let key = CloudSyncKey(entity: .configuration, id: CloudSyncConfiguration(name: name, payload: payload).id)
                try db.execute(sql: """
                    INSERT INTO cloudSyncState(key, value) VALUES (?, ?)
                    ON CONFLICT(key) DO UPDATE SET value = excluded.value
                    """, arguments: [stateKey, payload])
                if initial && previous == nil && defaults[name] == payload { continue }
                try db.execute(sql: "INSERT OR IGNORE INTO cloudSyncState(key, value) VALUES (?, ?)",
                               arguments: ["configuration.active.v1." + name, Data()])
                try db.execute(sql: """
                    INSERT INTO cloudSyncOutbox(entity, entityID, deleted, changedAt, version) VALUES (?, ?, 0, ?, 1)
                    ON CONFLICT(entity, entityID) DO UPDATE SET deleted = 0, changedAt = excluded.changedAt,
                        version = cloudSyncOutbox.version + 1
                    """, arguments: [key.entity.rawValue, key.id,
                        Self.milliseconds(initial ? Date(timeIntervalSince1970: 0) : modificationDates[name] ?? changedAt)])
            }
            try db.execute(sql: "INSERT OR IGNORE INTO cloudSyncState(key, value) VALUES (?, ?)", arguments: [initializedKey, Data()])
        }
    }

    func activeConfigurationNames() throws -> Set<String> {
        try writer.read { db in
            Set(try String.fetchAll(db, sql: "SELECT key FROM cloudSyncState WHERE key LIKE 'configuration.active.v1.%'")
                .map { String($0.dropFirst("configuration.active.v1.".count)) })
        }
    }

    func rememberConfiguration(_ value: CloudSyncConfiguration) throws {
        try setState(value.payload, for: Self.configurationPrefix + value.name)
        try setState(Data(), for: "configuration.active.v1." + value.name)
    }
}
