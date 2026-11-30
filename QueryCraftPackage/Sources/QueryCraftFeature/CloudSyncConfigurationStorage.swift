import Foundation
import GRDB

extension CloudSyncMetadataStore {
    private static let configurationPrefix = "configuration.v1."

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
    func captureConfigurations(_ values: [String: Data], defaults: [String: Data] = [:], namespace: String, changedAt: Date = .now) throws {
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
                        Self.milliseconds(initial ? Date(timeIntervalSince1970: 0) : changedAt)])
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
