import Foundation

/// Portable database authorization only. HTTP credentials/bindings, SSH grants,
/// local executables, client registrations and file-access bookmarks stay local.
enum MCPCloudConfiguration {
    static let prefix = "mac.mcp.v1."
    private struct Field {
        let name: String
        let read: (MCPPolicy) throws -> Data
        let apply: (inout MCPPolicy, Data) throws -> Void
        static func value<T: Codable>(_ name: String, _ path: WritableKeyPath<MCPPolicy, T>) -> Self {
            .init(name: prefix + name, read: { try encode($0[keyPath: path]) }, apply: {
                $0[keyPath: path] = try JSONDecoder().decode(T.self, from: $1)
            })
        }
    }
    private static var fields: [Field] { [
        .value("enabled", \.enabled), .value("allConnections", \.allConnections),
        .value("queryTimeoutSeconds", \.queryTimeoutSeconds), .value("maximumRows", \.maximumRows),
        .value("maximumResultBytes", \.maximumResultBytes), .value("sessionIdleSeconds", \.sessionIdleSeconds),
        .value("maximumSessions", \.maximumSessions), .value("optimizations", \.optimizations),
        .init(name: prefix + "disabledTools", read: { try encode($0.disabledTools.sorted()) }, apply: {
            $0.disabledTools = Set(try JSONDecoder().decode([String].self, from: $1))
        }),
    ] }

    private struct ConnectionGrant: Codable {
        var included: Bool
        var databases: [String]?
        var mode: MCPExecutionMode?
        var databaseModes: [String: MCPExecutionMode]
        var databaseAccess: MCPDatabaseAccess?
        init(id: UUID, policy: MCPPolicy) {
            included = policy.connectionIDs.contains(id)
            let rule = policy.connections[id.uuidString] ?? .init()
            databases = rule.databases?.sorted(); mode = rule.mode
            databaseModes = rule.databaseModes; databaseAccess = rule.databaseAccess
        }
        var rule: MCPConnectionPolicy {
            .init(databases: databases.map { Set($0) }, mode: mode,
                  databaseModes: databaseModes, databaseAccess: databaseAccess)
        }
    }
    private struct GroupGrant: Codable { var included: Bool; var mode: MCPExecutionMode? }

    static func values(_ policy: MCPPolicy, knownNames: Set<String> = []) throws -> [String: Data] {
        var values = try Dictionary(uniqueKeysWithValues: fields.map { ($0.name, try $0.read(policy)) })
        // Keep explicit default records for revoked/removed grants; dropping a
        // dictionary entry must revoke it on the other Mac as well.
        var connectionIDs = policy.connectionIDs.union(policy.connections.keys.compactMap(UUID.init(uuidString:)))
        var groupIDs = policy.groupIDs.union(policy.groupModes.keys.compactMap(UUID.init(uuidString:)))
        for name in knownNames {
            if let id = id(name, kind: "connection") { connectionIDs.insert(id) }
            if let id = id(name, kind: "group") { groupIDs.insert(id) }
        }
        for id in connectionIDs { values[prefix + "connection." + id.uuidString] = try encode(ConnectionGrant(id: id, policy: policy)) }
        for id in groupIDs {
            values[prefix + "group." + id.uuidString] = try encode(GroupGrant(included: policy.groupIDs.contains(id), mode: policy.groupModes[id.uuidString]))
        }
        return values
    }

    @discardableResult
    static func apply(name: String, payload: Data, to policy: inout MCPPolicy) throws -> Bool {
        if let field = fields.first(where: { $0.name == name }) { try field.apply(&policy, payload); return true }
        if let id = id(name, kind: "connection") {
            let grant = try JSONDecoder().decode(ConnectionGrant.self, from: payload)
            if grant.included { policy.connectionIDs.insert(id) } else { policy.connectionIDs.remove(id) }
            if grant.rule == MCPConnectionPolicy() { policy.connections.removeValue(forKey: id.uuidString) }
            else { policy.connections[id.uuidString] = grant.rule }
            return true
        }
        if let id = id(name, kind: "group") {
            let grant = try JSONDecoder().decode(GroupGrant.self, from: payload)
            if grant.included { policy.groupIDs.insert(id) } else { policy.groupIDs.remove(id) }
            policy.groupModes[id.uuidString] = grant.mode
            return true
        }
        return false
    }

    /// Three-way merge for an open settings draft: keep remote edits to fields
    /// the user has not touched, while retaining explicit edits in this draft.
    static func rebase(draft: MCPPolicy, original: MCPPolicy, latest: MCPPolicy) throws -> MCPPolicy {
        let known = Set(try values(draft).keys).union(try values(original).keys).union(try values(latest).keys)
        let before = try values(original, knownNames: known), edited = try values(draft, knownNames: known)
        let current = try values(latest, knownNames: known)
        var result = draft
        for (name, payload) in current where before[name] == edited[name] {
            try apply(name: name, payload: payload, to: &result)
        }
        try result.validate()
        return result
    }

    private static func id(_ name: String, kind: String) -> UUID? {
        let start = prefix + kind + "."
        guard name.hasPrefix(start) else { return nil }
        return UUID(uuidString: String(name.dropFirst(start.count)))
    }
    private static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(value)
    }
}
