import Foundation
import Testing
@testable import QueryCraftFeature

struct MCPRedisCommandTests {
    private func descriptor(_ name: String, flags: [String], categories: [String] = [],
                            children: [RedisReplyValue] = []) -> RedisReplyValue {
        .array([.bulkString(name), .integer(-2), .set(flags.map(RedisReplyValue.simpleString)),
                .integer(1), .integer(1), .integer(1), .set(categories.map(RedisReplyValue.simpleString)),
                .set([]), .set([]), .set(children)])
    }

    @Test func metadataMustMatchTheCommandAndSubcommand() {
        let child = descriptor("memory|usage", flags: ["readonly"])
        let parent = descriptor("memory", flags: [], children: [child, descriptor("memory|purge", flags: [])])
        #expect(MCPRedisCommand.isReadOnly(.array([parent]), name: "MEMORY", subcommand: "USAGE"))
        #expect(!MCPRedisCommand.isReadOnly(.array([parent]), name: "MEMORY", subcommand: "PURGE"))
        #expect(!MCPRedisCommand.isReadOnly(.array([parent]), name: "MEMORY", subcommand: nil))
        let resp2: RedisReplyValue = .array([.bulkString("strlen"), .integer(2), .array([.bulkString("readonly")]),
                                             .integer(1), .integer(1), .integer(1)])
        #expect(MCPRedisCommand.isReadOnly(.array([resp2]), name: "STRLEN", subcommand: "KEY"))
        for response: RedisReplyValue in [
            .null, .error("NOPERM"), .array([.null]), .array([.array([])]), .array([resp2]),
            .array([descriptor("foo", flags: ["readonly", "write"])]),
            .array([descriptor("foo", flags: ["blocking", "readonly"])]),
            .array([descriptor("foo", flags: ["readonly"], categories: ["@scripting"])]),
        ] {
            #expect(!MCPRedisCommand.isReadOnly(response, name: "FOO", subcommand: nil))
        }
    }

    @Test func directAndDelegatedReadsRespectScopeAndKeepDumpBinary() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let profile = MCPTests().profile(type: .redis)
        let session = PermissionDriverSession()
        let runtime = MCPRuntime(directory: root, registry: DatabaseDriverRegistry(drivers: [
            PermissionDriver(databaseType: .redis, session: session)
        ]))
        try await runtime.repository.insert(profile)
        var policy = MCPPolicy()
        policy.enabled = true
        policy.connectionIDs = [profile.id]
        policy.connections[profile.id.uuidString] = .init(databases: ["DB 8"], mode: .readOnly)
        let store = MCPPolicyStore(directory: root)
        try store.save(policy)
        func call(_ words: [String], database: String = "8", delegated: Bool = false) async throws -> MCPJSONValue {
            let args: [String: MCPJSONValue] = ["connection_id": .string(profile.id.uuidString),
                "database": .string(database), "arguments": .array(words.map(MCPJSONValue.string))]
            let result = try await runtime.call(delegated ? "querycraft_plugin_call" : "querycraft_execute_redis_command",
                arguments: delegated ? ["connection_id": .string(profile.id.uuidString), "tool": "execute_redis_command",
                                         "arguments": .object(args)] : args)
            return try #require(result.objectValue?["reply"])
        }
        let commands = [["info", "keyspace"], ["COMMAND", "info", "BF.INFO"], ["BF.INFO", "key", "SIZE"],
                        ["DUMP", "key"], ["dump", "missing"]]
        await session.queueRedisReplies([
            .bulkString("# Keyspace\r\ndb0:keys=4\r\ndb8:keys=1\r\ndb88:keys=5\r\n"),
            .array([.null]), .integer(42),
            .map([.init(key: .simpleString("base64"), value: .bulkString("AP8=")),
                  .init(key: .simpleString("byte_count"), value: .integer(2))]), .null,
        ])
        #expect(try await call(commands[0]) == "# Keyspace\r\ndb8:keys=1\r\n")
        #expect(try await call(commands[1], delegated: true) == .array([.null]))
        #expect(try await call(commands[2]) == "42")
        #expect(try await call(commands[3]) == .object(["base64": "AP8=", "byte_count": 2]))
        #expect(try await call(commands[4]) == .null)
        await #expect(throws: MCPFailure.self) { try await call(["INFO"], database: "9", delegated: true) }
        await #expect(throws: MCPFailure.self) { try await call(["SET", "key", "value"]) }
        await #expect(throws: MCPFailure.self) { try await call(["FLUSHALL"]) }
        #expect(await session.redisCommands == commands)
        #expect(await session.redisDatabases == Array(repeating: 8, count: 5))

        let read = descriptor("module.read", flags: ["readonly", "module"])
        await session.queueRedisReplies([.array([read]), .bulkString("value"), .error("NOPERM")])
        #expect(try await call(["module.read", "a b"], delegated: true) == "value")
        await #expect(throws: MCPFailure.self) { try await call(["other.cmd", "secret"]) }
        #expect(await session.redisCommands.suffix(3) == [["COMMAND", "INFO", "module.read"],
                                                        ["module.read", "a b"], ["COMMAND", "INFO", "other.cmd"]])
        await session.queueRedisReplies([.bulkString("lossy"), .error("ERR unknown command"), .bulkString(String(repeating: "a", count: 1025))])
        await #expect(throws: MCPFailure.self) { try await call(["DUMP", "key"]) }
        #expect(try await call(["BF.INFO", "key"]) == .object(["error": "ERR unknown command"]))
        policy.maximumResultBytes = 1024
        try store.save(policy)
        do {
            _ = try await call(["INFO"])
            Issue.record("Expected configured result limit")
        } catch let failure as MCPFailure {
            #expect(failure.code == .resultTooLarge)
        }
        await runtime.shutdown()
    }
}
