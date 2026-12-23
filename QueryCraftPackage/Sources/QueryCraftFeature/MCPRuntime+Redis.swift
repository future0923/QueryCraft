import Foundation

enum MCPRedisCommand {
    // Keep common reads usable on managed servers that disable COMMAND.
    private static let reads: Set<String> = [
        "GET", "MGET", "TYPE", "TTL", "PTTL", "EXISTS", "SCAN", "HGET", "HMGET", "HSCAN", "HLEN",
        "LLEN", "LRANGE", "SCARD", "SSCAN", "SISMEMBER", "ZCARD", "ZRANGE", "ZSCAN", "XRANGE",
        "XLEN", "PING", "DBSIZE", "INFO", "DUMP", "BF.INFO",
    ]
    private static let writes: Set<String> = [
        "SET", "SETEX", "PSETEX", "SETNX", "DEL", "UNLINK", "EXPIRE", "PEXPIRE", "PERSIST", "HSET",
        "HDEL", "LPUSH", "RPUSH", "LPOP", "RPOP", "SADD", "SREM", "ZADD", "ZREM", "INCR", "DECR", "XADD",
    ]

    static func execute(_ arguments: [String], on redis: any RedisWorkspaceSession, database: Int,
                        mode: MCPExecutionMode, policy: MCPPolicy, profile: ConnectionProfile,
                        confirmed: Bool) async throws -> MCPJSONValue {
        guard let command = arguments.first, !command.isEmpty else { throw MCPFailure("Missing Redis command.") }
        let name = command.uppercased()
        let subcommand = arguments.dropFirst().first?.uppercased()
        if name == "FLUSHDB" || name == "FLUSHALL" {
            guard mode == .fullAccess, name == "FLUSHDB" || policy.permitsAllObjectWrites(profile) else {
                throw MCPFailure("Redis flush requires full access to every affected database.", code: .accessDenied)
            }
            guard confirmed else { throw MCPFailure("Redis flush requires confirm_high_risk=true.", code: .confirmationRequired) }
        } else if writes.contains(name) {
            guard mode != .readOnly else {
                throw MCPFailure("Redis command is unavailable under the current MCP policy.", code: .accessDenied)
            }
        } else if !reads.contains(name), !(name == "COMMAND" && subcommand == "INFO") {
            guard !name.contains("|"), !["EVAL_RO", "EVALSHA_RO", "FCALL_RO"].contains(name) else {
                throw MCPFailure("Scripts and internal command names are unavailable on this route.", code: .unsupported)
            }
            let probe = try await run(["COMMAND", "INFO", command], on: redis, database: database)
            guard isReadOnly(probe, name: name, subcommand: subcommand) else {
                throw MCPFailure("COMMAND INFO did not establish a stateless read-only operation. The requested command was not executed.", code: .unsupported)
            }
            try Task.checkCancellation()
        }

        let reply = try await run(arguments, on: redis, database: database)
        if name == "DUMP" {
            // Old drivers decode blobs through UTF-8, which cannot be reversed reliably.
            if case .bulkString = reply {
                throw MCPFailure("Update the Redis driver for binary-safe DUMP replies.", code: .unsupported)
            }
            if case .map(let entries) = reply {
                guard let encoded = entries.first(where: { $0.key.text == "base64" })?.value.text,
                      case .integer(let count)? = entries.first(where: { $0.key.text == "byte_count" })?.value,
                      let size = Int(exactly: count), size >= 0 else {
                    throw MCPFailure("Invalid binary DUMP response.", code: .driverFailure)
                }
                return .object(["reply": .object(["base64": .string(encoded), "byte_count": .int(size)]), "truncated": false])
            }
        }
        if name == "INFO", let allowed = policy.connectionRule(profile).allowedDatabases, let text = reply.text {
            let indexes = Set(allowed.compactMap { RedisLogicalDatabase.index(from: $0) })
            let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).filter { line in
                guard line.hasPrefix("db"), let colon = line.firstIndex(of: ":"),
                      let index = Int(line[..<colon].dropFirst(2)) else { return true }
                return indexes.contains(index)
            }
            return .object(["reply": .string(lines.joined(separator: "\r\n")), "truncated": false])
        }
        return .object(["reply": redisValue(reply), "truncated": .bool(redisTruncated(reply))])
    }

    private static func run(_ arguments: [String], on redis: any RedisWorkspaceSession, database: Int) async throws -> RedisReplyValue {
        let invocation = RedisCommandInvocation(source: arguments.joined(separator: " "), arguments: arguments)
        return try await redis.executeRedisCommand(invocation, databaseIndex: database).reply
    }

    // Redis 7+ reports child flags separately (e.g. MEMORY USAGE vs MEMORY PURGE).
    // Never include a key or value in the metadata probe.
    static func isReadOnly(_ reply: RedisReplyValue, name: String, subcommand: String?) -> Bool {
        guard case .array(let commands) = reply, commands.count == 1,
              case .array(var descriptor) = commands[0], descriptor.count >= 6,
              descriptor[0].text?.uppercased() == name else { return false }
        if descriptor.count > 9 {
            guard let children = descriptor[9].elements else { return false }
            if !children.isEmpty {
                guard let subcommand, let child = children.first(where: {
                    guard case .array(let fields) = $0 else { return false }
                    return fields.first?.text?.uppercased() == name + "|" + subcommand
                }), case .array(let fields) = child, fields.count >= 6 else { return false }
                descriptor = fields
            }
        }
        guard let flags = descriptor[2].tokens, flags.contains("readonly"),
              flags.isDisjoint(with: ["write", "admin", "blocking", "pubsub"]) else { return false }
        if descriptor.count > 6 {
            guard let categories = descriptor[6].tokens,
                  categories.isDisjoint(with: ["@write", "@admin", "@blocking", "@pubsub", "@scripting", "@connection", "@transaction"]) else { return false }
        }
        return true
    }

    private static func redisTruncated(_ value: RedisReplyValue) -> Bool {
        switch value {
        case .array(let a), .set(let a): a.count > 1000 || a.prefix(1000).contains(where: redisTruncated)
        case .map(let a): a.count > 1000 || a.prefix(1000).contains { redisTruncated($0.key) || redisTruncated($0.value) }
        default: false
        }
    }
    private static func redisValue(_ value: RedisReplyValue) -> MCPJSONValue {
        switch value {
        case .null: .null
        case .simpleString(let s), .bulkString(let s): .string(s)
        case .integer(let n): .string(String(n))
        case .double(let n): .string(String(n))
        case .boolean(let b): .bool(b)
        case .array(let a), .set(let a): .array(a.prefix(1000).map(redisValue))
        case .map(let a): .array(a.prefix(1000).map { .object(["key": redisValue($0.key), "value": redisValue($0.value)]) })
        case .error(let s): .object(["error": .string(s)])
        }
    }
}

private extension RedisReplyValue {
    var text: String? {
        switch self {
        case .simpleString(let value), .bulkString(let value): value
        default: nil
        }
    }

    var elements: [RedisReplyValue]? {
        switch self {
        case .array(let values), .set(let values): values
        default: nil
        }
    }

    var tokens: Set<String>? {
        guard let elements else { return nil }
        let strings = elements.compactMap { $0.text?.lowercased() }
        return strings.count == elements.count ? Set(strings) : nil
    }
}
