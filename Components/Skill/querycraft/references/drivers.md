# Non-SQL drivers

The installed driver's advertised tools and server policy determine actual support. Database scope means logical DB number for Redis, index name for Elasticsearch, Topic name for Kafka, and database name for Milvus.

## Milvus

Discover Collections with `list_tables` and their fields with `describe_table` in the authorized `database` (usually `default`). Use `execute_milvus_request` with exact `collection`, `operation` (`query`, `get`, `search`) and a JSON options string in `body`. Discover the tool through `plugin_tools` when absent from the flat list. An older runtime or driver can require an update and client reconnection.

Query accepts Milvus `filter`, `outputFields`, `partitionNames`, `limit` and `offset`. Get requires `id`, either a scalar or array. Search accepts one query in `data` or one primary key in `ids`, plus `annsField`, `searchParams` and optional filter/fields. Use schema metadata to choose the vector field and dimension. Search-by-ID availability depends on the Milvus server. Multiple query vectors require separate calls. Grouped search supports `groupSize=1`.

`max_rows` bounds the returned entities and Get ID count. Query/Search require `offset + limit < 16384`. Narrow fields and row limits if the response exceeds the MCP byte budget. The returned `body` retains the native JSON envelope, including Search distances and vector values. Encode large primary keys as decimal strings and preserve their returned textual precision. A distance is interpreted using the collection's configured metric. This route provides read operations only.

## Redis

Use `execute_redis_command` with an `arguments` string array so keys and values are not split by shell quoting. Pass `database: "0"` or the intended logical DB. Prefer SCAN plus cursor handling over a full key enumeration. Key listings and details are live, not metadata-cache entries.

Numeric selectors and saved/display names such as `8` and `DB 8` identify the same logical DB for scope and mode checks. `mcp_access` advertises canonical numeric names. If a legacy policy contains conflicting aliases for one DB, the stricter object mode wins; changing the selector's spelling cannot raise access.

Built-in reads include `["INFO","server"]`, `["COMMAND","INFO","BF.INFO","DUMP"]`, `["BF.INFO","key"]` and `["DUMP","key"]`. These work independently of automatic command discovery. Redis may still reject a command through its ACL or lack the module. Check `reply.error` before interpreting results. Scoped INFO filters other databases’ keyspace rows and includes instance statistics.

For other stateless reads such as `BF.EXISTS`, QueryCraft checks the command or subcommand flags with COMMAND INFO. If discovery fails, the target command is skipped. DUMP returns `reply.base64` and `reply.byte_count`, or a null reply for a missing key. It needs a binary-safe Redis driver and the encoded result must fit the MCP byte budget.

Subscriptions, blocking commands, arbitrary Lua and session-state commands are unsupported. Choose the DB using `database`. Ordinary supported writes require data-write/full access to that logical DB. FLUSHDB requires full access to that DB and explicit high-risk confirmation. FLUSHALL requires all-database scope, connection full access, every explicit DB override also full access, and confirmation.

## Elasticsearch

Use `execute_request` with a relative path, method and optional JSON body string. Prefer an explicitly named authorized index. GET alone does not establish that an operation is safe; honor the server's request classification.

Data-write permits ordinary single-document writes. Full access to selected indices also permits supported index creation/deletion, mapping/settings and batch operations, with high-risk confirmation. Explicit multi-index paths and bulk headers are checked against each affected index's own mode; read-only overrides cannot be bypassed through a connection-wide grant.

Restricted scopes reject encoded paths, unauthorized query lookups, ingest pipelines and routes whose target cannot be verified. Supply explicit index names when object overrides exist. Document fields named `index`, `script` or `pipeline` remain document data. Start by inspecting the mapping. Resolve missing fields/types through actual driver metadata, not a similarly named field.

## Kafka

Use `peek_messages` for bounded reads; it does not commit consumer offsets. `consumer_groups` reports the selected Topic's groups and lag without changing offsets. A specific `offset` requires a `partition`; it is mutually exclusive with `timestamp_ms` (Unix milliseconds, per-partition seek) and `latest_count` (last N offset positions per partition). Exact `key` and top-level JSON `event_id` filters match full messages before output truncation; both supplied means AND. `max_scan_messages` bounds work; inspect `scan.complete`/`scan.status` before interpreting an empty result as absence. Use a specific partition/offset plus `cell_char_offset`/`cell_char_limit` to expand the same message. `read_committed=true` enables native transactional isolation, independently of whether consumer offsets are committed. Old drivers reject unsupported filtering/isolation instead of silently degrading.

`consumer_groups` includes decimal-string `beginning_offset`, `end_offset`, `committed_offset` and `lag`. A null lag has `lag_reason` and optional `error`; do not convert missing metadata to zero. Lag counts offset positions, not necessarily message count.

`send_message` requires data-write/full access to the actual Topic and returns the broker-confirmed partition/offset when available; an empty string is a valid empty message value. A connection's full-access default never overrides a Topic's explicit read-only mode. A timeout can mean the broker accepted the message but its acknowledgment was lost. Do not automatically resend. Metadata caching concerns Topic structure only, never messages or consumer lag.
