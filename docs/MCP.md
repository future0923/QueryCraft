# QueryCraft MCP 使用说明

SQL 查询结果直接导出 XLSX / CSV 的本地 MySQL MVP：见 [查询导出说明](MCP_QUERY_EXPORT.md)。

开发版使用 `QueryCraft Dev` 服务显示名和 `querycraft-dev` 客户端配置项；正式版保持 `QueryCraft` / `querycraft`。命名根据数据目录区分，stdio 与 HTTP 一致。Dev 安装后的程序目录名为 `QueryCraft Dev MCP.app`，Skill 安装到各客户端的 `skills/querycraft-dev`，正式版仍为 `skills/querycraft`。重新“一键添加”会迁移能验证归属的旧开发版 `querycraft` 配置；正式版及手动修改的冲突项保留。两种环境的客户端配置收据分别管理。

QueryCraft MCP 是独立的原生 macOS 程序。安装后，数据库工具不依赖
QueryCraft 主窗口；只有 `open_table` 和 `execute_and_show` 需要打开桌面应用。
支持范围跟随已安装的 MySQL、PostgreSQL、Doris、Redis、Elasticsearch、Kafka、Milvus 驱动。

可选的独立 SSH 插件提供服务器账号、连接测试、命令执行、SFTP 文件操作和可断线重连的长任务，采用单独授权；安装、工具与限制见 [SSH_MCP.md](SSH_MCP.md)。
不需要安装 Node.js、npm、Docker 或数据库代理中间件。

## 多台 Mac 与 iCloud 同步

2026-11-30 候选版新增 MCP 配置同步，尚未作为新版本公开发布。两台 Mac 使用支持此功能的版本、登录同一 iCloud 账号并开启 QueryCraft 同步后，MCP 开关、数据库连接与分组授权、对象范围、工具开关、执行限制和性能设置可同步；撤销授权也会同步。已有权限草稿保存时会合并远端未被本机修改的字段。

MCP 程序安装、客户端注册、HTTP 地址/端口/token、SSH 授权和本机文件/钥匙串访问授权仍由每台 Mac 单独配置。换电脑后先安装 MCP、添加客户端并完成必要的本机授权，再核对同步来的权限；不要把“权限同步”理解为同步客户端配置文件或复制系统授权。MCP 本地功能免费，iCloud 同步权益规则见[付费同步说明](PAID_SYNC_PLAN.md)。

## 安装与接入

1. 打开 QueryCraft「设置 → MCP」，点击「安装」。安装器验证签名和签名者、
   在暂存目录执行 MCP 握手与资源自检，再替换本地安装；更新失败恢复旧包。
2. 启用 MCP，在「权限管理」选择连接或分组，限定数据库范围和执行权限，保存。
3. 使用已保存密码的连接，可点击「已保存的密码 → 授权」。主程序统一迁移已选连接的旧凭据，
   不再由 MCP 按连接逐条请求系统权限。主程序与 MCP 共用同一钥匙串保险库；新增、修改密码
   继续使用同一份系统访问权限，连接数量不影响授权次数。MCP 的连接和数据库权限仍分别生效。
   后台 MCP 请求不会自动弹出钥匙串窗口。此功能需要同时更新主程序和 MCP；旧 MCP 会提示升级。
   若登录钥匙串未解锁，或原有程序尚无权限读取某条旧密码，迁移会明确失败，
   不会连续弹窗。请先解锁钥匙串；仍不可读时，在连接编辑器重新保存该密码。
4. 选择 stdio 或 HTTP，选择客户端后点击「一键添加」，重新连接 MCP 或重启客户端。
   Codex、Claude Code、Cursor、VS Code、OpenCode 支持自动添加和移除。
   其他客户端可复制配置；共提供 Claude Code、Cursor、CodeBuddy Code、ZCode、TRAE、VS Code、Windsurf、Codex、DeepSeek Harness、OpenCode、Pi、Cherry Studio 12 个配置入口。
   Codex 使用 TOML，DeepSeek Harness 使用 YAML，其他使用相应 JSON 结构。Pi 需安装 MCP 桥接扩展；Pi 和 DeepSeek Harness 当前仅提供 stdio 模板。

「一键添加／一键移除」只管理用户配置中的 `querycraft` 条目。已有文件在修改前生成
私有备份（文件名包含 `.querycraft-backup-`）；重复添加不会产生重复条目。
添加后可再次点击以更新 stdio/HTTP 方式或令牌。移除保留其他 MCP、客户端设置和数据库授权。
添加和移除后需重新连接 MCP 或重启客户端，使其重新读取配置；移除不会强制结束客户端已建立的会话。
如需立即撤销数据库访问，关闭「启用 MCP」并保存。
同名配置不属于本应用或被手动修改时，拒绝覆盖／移除；完全一致的手动复制配置可直接接管。
检测到文件损坏、符号链接或操作期间的外部修改时保留原文件，并提供错误反馈。

| 客户端 | 自动配置位置 |
| --- | --- |
| Codex | `$CODEX_HOME/config.toml`，默认 `~/.codex/config.toml`；需要本机 Codex CLI |
| Claude Code | `~/.claude.json`；设置 `CLAUDE_CONFIG_DIR` 时使用其中的 `.claude.json` |
| Cursor | `~/.cursor/mcp.json` |
| VS Code | 默认 Profile 的 `~/Library/Application Support/Code/User/mcp.json`；自定义 Profile 使用复制配置 |
| OpenCode | `$XDG_CONFIG_HOME/opencode/opencode.json`，默认 `~/.config/opencode/opencode.json`；支持绝对路径 `OPENCODE_CONFIG` |

Codex 配置由其原生命令行工具在隔离暂存目录解析与修改，保留模型、代理、其他 MCP 和 TOML 注释。
JSON 配置按语义合并并重新排版；带注释的 JSON / JSONC 暂使用复制配置，避免丢失注释。
项目级同名 MCP 可能覆盖用户配置，请在客户端检查实际生效的条目。

stdio 由客户端按需启动。HTTP 通过用户级 launchd 任务运行，关闭主程序后继续服务；
设置页可以启动、停止服务或轮换 Bearer Token。默认只监听 `127.0.0.1:5226/mcp`。
修改监听地址、端口或路径后，需要停止并重新启动 HTTP 服务；令牌及权限修改在后续请求生效。
停止服务不保存编辑中的设置，即使填写了无效端口也能停止，未保存的内容保留。
远程访问必须配置 Host / Origin 白名单。HTTP 本身不提供 TLS，跨网络部署应通过 HTTPS 反向代理接入。

安装位置为 `~/Library/Application Support/QueryCraft/MCP/QueryCraft MCP.app`；
Dev 使用独立的 `QueryCraftDev` 目录。更新使用当前桌面应用随附的 MCP 包。
卸载 MCP 保留连接、钥匙串密码和授权设置；HTTP 服务先停止，再移除可执行程序。
已经由客户端启动的 stdio 进程在断开连接前可能仍在运行；立即撤销访问请关闭「启用 MCP」并保存。

## 权限与六类驱动

| 驱动 | 授权范围 | 功能 |
| --- | --- | --- |
| MySQL / PostgreSQL | 数据库 | 表/视图、结构、SQL、批量执行、会话、事务、例程定义 |
| Doris | 数据库 | 表/视图、结构、SQL、批量执行；不提供事务保证 |
| Redis | 逻辑 DB 编号 | 键及结构、内置及服务端确认的只读命令、受授权的写命令。完整访问可显式确认清库 |
| Elasticsearch | 索引、别名或数据流名称 | 元数据、受权限约束的 REST 请求 |
| Kafka | Topic 名称 | 结构、消息读取、发送、消费组和积压；读取不提交消费偏移 |

未安装或缺少对应能力的驱动返回明确错误。API 5 是当前驱动要求，不兼容的旧驱动
不会因为 MCP 启动而被删除或替换。请在桌面驱动管理中安装兼容版本。

操作权限按数据库/对象 → 连接 → 分组 → 默认只读的顺序继承，最细一级有明确设置时直接采用，可覆盖上级的只读、数据读写或完整访问；只有未设置时才向上查找。不再提供全局权限上限。连接授权、允许访问的对象名单、工具开关和数据库账号权限仍独立校验。
设置仅保留一排「接入／连接权限／工具开关／执行限制／发现与性能／调用记录」页面；「全部设置」目录可定位原有每项配置，打开目录或切换页面不会修改已保存的权限。
「连接权限」按实际分组直接列出所有连接，不折叠分组。每行分别展示连接信息、访问权限及对象范围；通过“设置范围”打开独立弹窗，限定数据库、Redis DB、Elasticsearch 索引或 Kafka Topic，不再在连接列表中插入编辑器。分组首行支持批量设置权限。
旧配置中部分连接单独授权的分组显示「逐个连接设置」，不会在打开设置时自动改为整组授权。整组授权可包含以后加入的连接；取消自动授权会保留当前成员。
“筛选”按需打开轻量输入框，支持连接、分组、驱动、地址、数据库和 ID；默认直接展示完整列表。批量操作可授权当前列表中尚未授权的连接，或撤销全部授权。撤销单个连接会展开其隐式授权，同时保留其他分组的自动授权和已有数据库规则。
各页直接展示配置，不再有“访问权限”父级或“高级设置”展开层；窄窗口使用紧凑标签，保持同一排导航。分组权限是默认值，修改分组不会覆盖已有连接和对象的明确设置；连接选择“使用默认权限”、对象选择“随连接权限”即可恢复继承。
设置不同环境权限时，可将生产分组设为只读、测试分组设为数据读写、开发分组设为完整访问，再为需要例外的连接或对象单独设置。通过「检查并保存」核对最终权限。旧配置中的全局 mode 字段不再参与计算，重新保存时移除；已有分组、连接、对象设置及授权范围保留，没有任何明确设置时默认只读。主程序和独立 MCP 需要同时更新，并重新连接已运行的 MCP 客户端，确保加载新版权限逻辑。
范围弹窗支持自动加载名称、筛选、全选结果、清空选择、手动添加精确名称和对象级权限。“取消”丢弃本次范围编辑；“应用”仅更新主页面草稿，再通过“检查并保存”生效。加载时保留名单与固定表格，失败不会清空已有结果。
「全部设置」位于左下方现有操作栏；顶部仅保留居中的单排页面导航。目录中单击整行即可跳转，关闭后再定位对应设置。
「连接权限」首先显示连接授权范围，然后按分组设置权限；权限含义直接显示简短说明，悬停可查看详细规则。
「接入」将 MCP 已安装版本、可升级提示、安装/升级/修复操作集中在顶部；检测到新版本时明确显示目标版本，并提供升级按钮。统一凭据授权、客户端配置、HTTP 全部参数及服务控制、Skill 保持原有功能；「调用记录」保留摘要开关、记录详情、重新检查与清空。
字号与其他设置页一致；配置预览保持 3～6 行，底部操作区保持紧凑。「检查并保存」展示最终连接和对象权限、执行限制及停用工具，不展示访问令牌正文。
同一设置窗口内切换页面保留 MCP 的页签、连接选择和未保存的编辑，不会每次重新初始化。
进入时先在后台读取基础设置，随后独立检查签名、版本和 HTTP 状态；检查期间已加载的设置可以继续编辑。
「重新检查」会更新运行状态及连接列表，保留未保存的权限；运行状态检查失败也不会清空已加载的设置。
数据库范围可选「全部／指定／禁止」；切换模式保留已选名单。指定名单为空或选择禁止时，所有驱动均拒绝数据库访问。
连接授权和数据库授权分别校验，关闭 MCP 默认拒绝所有访问；工具和资源读取遵循同一策略。
数据库列表可以发现、搜索和勾选，也可以手动填写精确名称。

- **只读**：拒绝写语句；MySQL / PostgreSQL 查询使用数据库只读事务，结束或失败时回滚；显式只读会话事务同样以 `START TRANSACTION READ ONLY` 开始。
- **数据读写**：允许插入及带可验证过滤条件的更新、删除，拒绝 DDL。
  当前可验证过滤为字段与常量比较、以 AND 连接；恒真条件及复杂谓词需完整访问。
- **完整访问**：可执行 DDL 等高级操作。破坏性 SQL、删除连接、清库及危险 REST 操作
  还需在调用中显式设置 `confirm_high_risk: true`。客户端仍应向用户展示操作内容。

完整访问可应用于「指定」名单内的单个数据库，不要求放开其他数据库。SQL 按实际写入/DDL 目标核对对象权限；跨库来源为只读不会阻止向另一个已授权可写库写入，但不能通过完整访问连接修改一个明确只读的目标库。PostgreSQL 的 schema 属于所选数据库。`list_connections` 的 `mcp_access` 返回默认模式、独立对象范围和对象级覆盖，客户端应据此判断权限。

数据库范围校验检查直接引用的数据库/对象，不能替代数据库账号权限。
视图、别名、函数以及服务端配置可能引用其他数据；需要严格隔离时应使用数据库侧最小权限账号。
只读/数据读写模式对函数使用安全集合；完整访问允许授权命名空间中的受支持函数。显式越界/服务器文件函数、无法跟踪的会话控制和动态语句仍受限制；名单范围内的元数据发现使用专门工具，`plugin_tools` 无需先选库。DDL 在 MCP 事务中的限制属于驱动跟踪能力，不是缺少授权。
Doris 没有与 MySQL / PostgreSQL 相同的事务只读保证。Elasticsearch 的指定索引完整访问支持建删索引、映射、设置和受支持的批处理；逐个核对 URL、批处理头中的对象权限，文档内名为 index/script/pipeline 的普通字段不会被当成权限指令。越界查询查找、ingest pipeline、编码路径和无法验证的路由仍受限制。Redis 不开放订阅、阻塞命令、任意 Lua 或连接状态控制；FLUSHDB 检查当前 DB，FLUSHALL 检查全部 DB 范围及每个对象覆盖。

### Redis 只读命令

用 `querycraft_execute_redis_command` 传入连接 ID、逻辑库和按参数拆分的字符串数组。例如查询 DB 8 上布隆过滤器的信息时，可以传入下面的参数。

```json
{"connection_id":"<连接 ID>","database":"8","arguments":["BF.INFO","example-key"]}
```

- `["INFO","server"]`、`["COMMAND","INFO","BF.INFO","DUMP"]`、`["BF.INFO","example-key"]` 和 `["DUMP","example-key"]` 可直接使用只读权限。服务端仍按自身版本、模块和 ACL 判断是否支持。只授权部分逻辑库时，`INFO` 保留实例级统计，过滤未授权库的 `dbN:` 行。
- 其他查询用同一连接的 `COMMAND INFO` 核对命令或子命令的只读标志，例如 `BF.EXISTS` 和 `MEMORY USAGE`。若服务端禁止探测或无法确认是无状态只读操作，MCP 返回 `UNSUPPORTED_CAPABILITY`，不执行目标命令。内置查询不依赖探测。
- `DUMP` 返回 `reply.base64` 和原始字节数 `reply.byte_count`。键不存在时 `reply` 为 `null`。旧驱动只能提供经过文本解码的数据时会提示更新驱动。Base64 编码后的结果受现有 MCP 结果字节上限约束，超限返回 `RESULT_TOO_LARGE`，不会返回残缺的序列化数据。

## 工具与结果

所有工具以 `querycraft_` 开头，可在设置中逐项关闭：

- 元数据：`list_connections`、`list_databases`、`list_tables`、`describe_table`、`get_schema_context`、`list_routines`、`get_routine_source`。
- SQL：`execute_query`、`execute_batch`、`get_batch_results`、`open_session`、`close_session`、`begin_transaction`、`commit_transaction`、`rollback_transaction`。
- Redis：`execute_redis_command`；Elasticsearch：`execute_request`。
- Kafka：`peek_messages`、`send_message`、`consumer_groups`。
- 连接：`add_connection`、`duplicate_connection`、`remove_connection`。
- 桌面：`open_table`、`execute_and_show`；驱动发现与统一调用：`plugin_list`、`plugin_tools`、`plugin_call`。

资源 URI 包括 `querycraft://connections`、`querycraft://connections/{connection_id}/databases`，
以及 `tables`、`table-schema` 模板。权限和工具开关与对应工具一致。

会话及最大会话数限制属于创建它的 MCP 客户端；HTTP 服务最多接纳 32 个协议会话。每个会话同时只能执行一个操作，空闲后自动关闭。
修改连接配置或执行级别后要重新打开会话；权限撤销或配置损坏后仍可关闭/回滚已有会话。
SQL 脚本先整体解析和校验，再逐条执行；执行中每条语句重新检查权限。原子批量执行仅限支持事务的
MySQL / PostgreSQL 的查询和 DML。两类驱动的事务中均不执行 DDL；DDL 仅限完整访问下独立执行。
会话控制和无法分类的 SQL 在执行前拒绝，避免驱动执行成功后无法跟踪事务状态。
错误、取消和超时不会自动重试写操作。

查询超时留空时继承 QueryCraft 的全局查询设置（保存 MCP 设置时同步），0 表示不限时，正整数覆盖。
当前连接模型没有单独的连接超时设置，因此不显示不存在的“继承连接配置”。
连接建立、提交、回滚仍有独立超时保护；不限时查询仍受连接数与结果大小约束。

结果保留 NULL、列类型、大整数/小数文本精度与二进制预览，受最大行数、结果字节数、
单元格长度及超时限制，截断会明确标记。`execute_and_show` 只执行一次，桌面显示收到的结果快照，
复用 QueryCraft 原生结果表格、查找、复制和导出；快照不可直接编辑。
桌面展示失败会保留已执行的查询结果并返回 `display_status: failed`，不要为重试展示重复执行 SQL。
例程定义来自 `information_schema.routines`，权限不足可能返回 NULL，也受服务端定义长度限制。

## AI 调用体验与可选 Skill

MCP 初始化会提供连接发现、结构核对、限量查询、长字段展开和失败处理说明。
工具附带只读/破坏性提示；这些提示不替代服务端权限检查。

- `execute_batch` 默认返回 `total_statements`、`succeeded`、`failed`、`not_executed`、
  `completed`、`transaction` 和失败摘要，避免重复输出每条 SQL。计数表示语句执行结果，不代表持久化写入；
  只有工具自管事务确认提交后 `committed` 才为 true，`active` 表示仍由会话持有事务。
  失败停止时相同摘要放在 `error.details` 中；继续执行遇到错误仍按部分失败记录历史。
  使用返回的 `batch_id` 调用 `get_batch_results(connection_id, database, batch_id, offset, limit)` 分页读取明细，
  不建立数据库连接、不再次执行 SQL。页默认 20 条、最多 100 条，且按响应字节限制缩小；语句下标从 0 开始。
  明细仅保留在执行它的同一 MCP 进程内，最多 10 分钟、16 批、合计 32 MiB，单批最多 8 MiB；
  超额批次返回 `details_available: false`，到期、重启或容量淘汰后无法读取。
  读取须使用原连接配置、数据库及未变更的权限，并同时允许 `execute_batch` 和 `get_batch_results`。
  小批次可显式传 `result_mode: "detailed"` 获取内联结果；绝不能为重新取结果而重复执行写入。
- `get_schema_context` 默认返回 8 张表的紧凑字段上下文，可用 `max_tables`（每页最多 20）、
  `max_chars` 调整；`format: "detailed"` 返回含 DDL 的结构。
  两种格式均返回 `total_tables`、`returned_tables`、`remaining_tables`、`has_more`、`next_table_offset`；
  保持数据库、schema、tables 和格式不变，将下一页位置作为 `table_offset` 继续读取。默认目录按完整对象名称排序；
  显式 `tables` 保留请求顺序。分页期间外部目录变化时应从首重新读取，不跨目录版本合并结果。
  紧凑模式还受字符预算约束：后续表放不下时留到下一页；单表过大则在 `incomplete_tables` 明确列出，
  用 `describe_table` 获取完整列和 DDL。若连表头都放不下，应增大 `max_chars` 后重读该页。
  表注释优先取详情元数据，缺失时复用 SQL 对象总览，按完整 schema、对象名及类型匹配；不解析 DDL 猜测。
  MySQL、PostgreSQL、Doris 展示驱动实际提供的表注释；Redis、Elasticsearch、Kafka 无 SQL 表注释时不伪造，
  详细结构的 `comment` 返回 null。字段注释及 ES 映射保持原数据来源。
- 字符串默认每格 200 个字符，展开返回 `offset`、`next_offset` 和 `truncated`。
  先把查询缩小到目标行和列，再用 `cell_char_offset` 续读，避免反复拉取整张结果表。
- 设置支持直接工具、按需发现和两者同时。按需模式用 `plugin_list` →
  `plugin_tools(connection_id)` → `plugin_call`，避免一次载入全部驱动参数。
  工具权限仍在调用时校验；会话回滚和关闭保留直接入口。
- 元数据缓存默认 30 秒，可设置为 0 关闭；`refresh: true` 绕过缓存。
  缓存绑定连接配置、数据库、schema、参数和权限快照；当前运行时执行 DDL 前后失效。
  其他客户端或外部程序的变更最多等待缓存 TTL，需要立即确认时强制刷新。
  Redis 键、普通 SQL 结果、消息内容和消费组积压不进入元数据缓存；批量执行明细使用上述独立短期缓存。
- 最多保留 4 个空闲元数据连接，60 秒回收，可配置为 0 关闭。
  普通 SQL 继续使用独立连接，跨调用复用通过显式会话进行；避免连接状态串扰。
- 错误返回结构化 `code`、`message`、`recovery` 和 `automatic_retry: false`。
  数据库原生错误与 MCP 权限拒绝分开：`DATABASE_NOT_FOUND`、`DATABASE_ACCESS_DENIED`、
  `AUTHENTICATION_FAILED`、`CONNECTION_FAILED`、`TLS_FAILED`、`DRIVER_UNAVAILABLE` 和
  `DATABASE_ERROR` 分别描述目标库、服务端权限、认证、连接、TLS、驱动不可用及其他数据库错误。
  `ACCESS_DENIED` 仍表示 MCP 授权拒绝，不应据数据库账号权限错误要求用户扩大 MCP 授权。
  `error.details` 按实际可用字段包含 `phase`、`database_type`、`native_code`、`sql_state`、
  `http_status` 或允许列表内的 Redis `response_code`。阶段为 `driver_load`、`connect`、
  `execution`、`statement`、`query_context` 或 `transaction`；批量失败保留原摘要和原生诊断。
  不返回原生错误文本、连接串、密码、服务端响应体或任意 NSError 附加字段，也不根据文本猜测原因。
  库不存在时应不传 `database` 调用 `list_databases` 核对授权范围内的准确库名，再显式选择；
  不额外对每次查询预先列库，不自动替换相似库名，不自动重试写入。

  | 驱动 | 可用原生诊断与降级 |
  | --- | --- |
  | MySQL / Doris | 共享 MariaDB 传输层的数字错误码及 SQLSTATE；包含连接选库失败。Doris 保留其实际返回的 MySQL 协议错误，不从错误文本推断。 |
  | PostgreSQL | 服务端结果的 SQLSTATE；libpq 建连失败通常只保留文本而没有结构化 SQLSTATE，返回一般 `DATABASE_ERROR` 和连接阶段，不猜测认证或库不存在。 |
  | Redis | 允许列表内的 RESP 错误 token，以及 hiredis 已保留的 IO/EOF/超时数字码；普通文本错误保持一般数据库错误。 |
  | Elasticsearch | 已分类的 HTTP 状态、网络、TLS 和超时错误；404 不推断为数据库不存在。显式 REST 工具原有 HTTP 响应结果格式保持不变。 |
  | Kafka | 已保留的协议数字码；旧 librdkafka 路径将多种失败存为文本时，保持一般数据库错误，不把所有 `.network` 枚举值认定为网络异常。 |

  诊断需要新版 MCP 与对应新版驱动共同生效；旧驱动没有结构化标识时保留通用 `DRIVER_FAILURE`，
  不反射私有错误字段或解析其描述。此传递使用 Foundation `CustomNSError`，不新增 Driver API 协议要求。
  超时、取消或输出过大可能发生在写入完成之后，不要自动重试写入。
  凭据问题分别返回 `CREDENTIAL_ACCESS_DENIED`、`CREDENTIAL_AUTHORIZATION_CANCELLED`、
  `CREDENTIAL_UNAVAILABLE`。在设置中重新授权或解锁钥匙串；缺失的密码需到连接编辑器重新保存。
  「授权完成」只会在所选连接的已保存凭据全部读取成功后出现。

「调用记录」保留最近 500 条调用摘要，包括工具名、连接 ID、耗时、结果大小与错误码。
不保存 SQL、参数、凭据、原始异常或结果正文。可关闭记录或清空已有记录。
各独立进程共享本机记录，设置页保留已有列表直到重新检查成功。

QueryCraft Skill 独立发布和下载，主程序不内置 Skill 资源。设置页提供 Shared（`.agents/skills`）、
Codex（`.codex/skills`）、Claude Code（`.claude/skills`）安装目标以及更新/卸载入口。
Skill 教授七类驱动的工作流，依赖已配置好的 MCP；不需要 QueryCraft CLI。
安装器通过文件摘要识别自己管理的文件；发现本地修改、额外文件或符号链接时保留文件。
不同客户端对 Skill 的发现方式不同，只有支持对应 Skill 目录的客户端会加载；MCP 始终可单独使用。

## 构建与验证

使用 XcodeBuildMCP 依次构建 `QueryCraft` 与 `querycraft-mcp` 两个 scheme，保持同一架构、配置和 DerivedData 后：

```bash
python3 scripts/package-mcp.py \
  --build-dir .build/DerivedData/Build/Products/Debug \
  --output '/tmp/QueryCraft MCP.app' --development
python3 scripts/test-mcp-protocol.py '/tmp/QueryCraft MCP.app/Contents/MacOS/querycraft-mcp'
```

协议服务位于独立的 `QueryCraftMCPPackage`，MCP SDK 与 NIO 不再链接进主程序。
它引用 `QueryCraftFeature` 动态库产品，与驱动保持同一模块身份；共享权限、凭据和驱动接口仍在原框架中。
`querycraft-mcp` 构建出的可执行文件需要通过上述脚本补齐框架、资源、凭据助手和签名后分发，不能直接作为完整安装包。
`--self-test` 验证协议握手与 SQL 资源，`--check-drivers --data-dir <隔离目录>` 列出实际加载的驱动。
Dev 主程序安装不再附带 MCP；release 构建仅在 MCP 有相关改动时独立打包。协议测试不读取用户连接或访问真实数据库。

### 新增连接的认证与传输

`add_connection` 可指定 `authentication`（`usernamePassword`、`apiKey`、`none`）、
`tls_mode`（`disabled`、`required`、`verifyCA`、`verifyIdentity`），以及 Kafka 的
`kafka_sasl_mechanism`（`PLAIN`、`SCRAM-SHA-256`、`SCRAM-SHA-512`）。API Key 仅适用于
Elasticsearch。未提供凭据的 Kafka / Elasticsearch 默认使用无认证；TLS 默认仍为
`verifyIdentity`，本机明文测试服务须显式选择 `disabled`。密码或 API Key 通过 `password`
参数存入钥匙串，不写入连接配置或调用历史。

### 开发验收

六驱动真实服务验证使用 `scripts/test-mcp-live.py`，需要 Docker，自动创建并清理独立的
本机测试容器。`scripts/test-mcp-desktop.py` 验证签名安装、更新回滚、launchd 和原生页面
离屏渲染，并检查宿主退出后服务可用及已保存任务重新启动；加 `--drivers-dir` 可检查桌面加载六类驱动。
日常验证使用 `--render-only` 或 `--component-checks`，不会注册 launchd 后台服务。
验证 HTTP 常驻、宿主退出后继续运行及登录恢复时，需显式加 `--launchd-checks`；这类测试会实际注册
macOS 后台项目，可能触发“App 后台活动”通知。临时项目在测试结束后清理，通知可能仍留在通知中心。
`scripts/test-mcp-lifecycle.py` 验证客户端退出、并发断开重连及服务重启后的会话失效。
实库脚本加 `--drivers mysql,doris --stress` 验证两库并发及断开时的事务回滚。
`python3 scripts/test-mcp-database-errors.py <六类已打包驱动目录>` 验证签名、动态加载及错误诊断链路；
使用本机临时协议模拟服务，不读取已保存账号、不访问真实数据库。覆盖 MySQL/Doris 未知库、
PostgreSQL 建连缺失 SQLSTATE 的降级、Redis/Elasticsearch 认证失败，以及 Kafka 包加载；
Kafka 原生协议错误映射另由驱动单元测试验证。此脚本不能替代六类服务的实库验收。
`scripts/test-mcp-credentials.py` 仅操作新建的临时钥匙串条目并清理；
`scripts/test-mcp-clients.py` 使用已安装的客户端 CLI 检查生成配置。
`scripts/test-mcp-codex.py MCP可执行文件 --codex Codex可执行文件` 使用隔离配置验证 Codex 真正的聊天 MCP 连接、工具发现与调用；
加 `--transport http` 验证 HTTP。测试只创建临时协议上下文，不发送模型请求。具体覆盖与限制见
[MCP_IMPLEMENTATION.md](MCP_IMPLEMENTATION.md)。

## 独立组件安装与更新

MCP 与 Skill 的版本和兼容范围由 `Components/versions.json` 声明，各自发布到资源服务 `/components/`。设置页的安装/升级从签名目录下载，不再复制主程序内部安装包。未发布或网络失败显示错误并保留现有安装与授权。

MCP 目录使用 `Versions/<version>-<build>/QueryCraft MCP.app` 和原子切换的 `Current`。客户端命令固定为 `MCP/bin/querycraft-mcp`，启动器校验签名后 exec 到真实版本路径。已有会话使用旧版本的框架和资源，新连接使用新版本。主程序关闭后也可调用：

```sh
querycraft-mcp --check-updates --data-dir /absolute/data-directory
querycraft-mcp --update --data-dir /absolute/data-directory
querycraft-mcp --rollback --data-dir /absolute/data-directory
querycraft-mcp --update-skill --skill-target codex --data-dir /absolute/data-directory
```

也可用 `--skill-destination /absolute/skill-directory` 指定项目或其他客户端位置。更新/回退时若该配置的 HTTP 服务正在运行，使用已保存配置重启；stdio 客户端重新连接后使用新版本。旧客户端可继续使用原路径，在设置页重新添加后迁移到固定入口。

Skill 按兼容 MCP 范围选择版本。MCP 回退后，再更新 Skill 会选择仍兼容的版本；对仍兼容的 Skill 不自动降级。安装和卸载保留本地修改；MCP、Skill 和主程序不要求版本号一一相同。六类驱动仍按现有 Driver API 独立安装，本次组件拆分不增加驱动版本。

开发组件源与生产组件源隔离：Dev 只读取 `QUERYCRAFT_DEV_COMPONENT_CATALOG_BASE_URL` 或应用的 `QCDevelopmentComponentCatalogBaseURL`，不会继承生产变量或生产默认地址。未配置时，MCP/Skill 的检查、安装、升级及修复都会返回明确提示并保留本地组件，不发起生产下载。正式版继续使用 `QUERYCRAFT_COMPONENT_CATALOG_BASE_URL` / `QCComponentCatalogBaseURL`。独立 MCP 的组件 CLI 也按 `--data-dir` 选择相同渠道。当前未配置开发源，Dev 组件由本地构建安装；没有发布独立开发源。

SSH 传输新增 MCP 专用的 `ssh_start_transfer`、`ssh_transfer_status`、`ssh_cancel_transfer`、`ssh_forget_transfer`。进度来自 0.5 插件实际字节，结果可跨客户端重连查询，旧插件保留无实时进度的兼容行为。详见 [SSH_MCP.md](SSH_MCP.md#传输进度与结果ssh-插件-050)。

SSH 0.6.0 还支持保存的跳板链、本机 SSH agent，以及在 SSH 设置中预览导入 ~/.ssh/config。账号及授权继续由同一份配置供页面和 MCP 使用；使用新配置前重连更新后的 stdio 客户端。详见 [SSH 说明](SSH_MCP.md)。

`querycraft_runtime_info` 可查看当前进程实际使用的宿主/SSH 插件版本、能力及是否需要重连，不会为了自检连接服务器。SSH 0.7.0 错误还可返回具体账号、跳数和失败阶段；老插件保留原错误格式。详见 [SSH 诊断说明](SSH_MCP.md#逐跳诊断与版本自检070)。

### 常用 Shell 脚本

支持 `querycraft_shell_list/get/create/update/delete`，通过 `plugin_id=shell` 也可发现和调用。本机库独立于 SSH 插件，名称、说明、正文持久化保存；写操作要求对应工具已启用，修改/删除必须匹配 expected_revision。查询有分页及响应大小上限。保存不执行，运行仍使用原有 SSH 工具及连接授权、命令确认。完整字段和示例见 [SSH MCP：保存常用 Shell](SSH_MCP.md#保存常用-shell本机脚本库)。

## Kafka 排障读取参数

`peek_messages` 默认从最早位点读取，且不提交消费位点。`offset`（必须同时给出 `partition`）、`timestamp_ms`（Unix 毫秒，按各分区定位）和 `latest_count`（各分区末尾 N 个 offset 位置）互斥；后者不是跨分区时间排序或精确消息计数。

可用 `key` 精确匹配完整 key（区分大小写，二进制 key 使用表格显示的 base64），用 `event_id` 精确匹配正文顶层 JSON `eventId` 字符串或数字；同时提供时为 AND。不会把嵌套字段、正文任意子串、布尔值或 tombstone 当成事件 ID。筛选发生在正文截断之前。扫描默认最多 10000 条，可用 `max_scan_messages` 设为 1～100000，并同时受 30 秒和 64 MiB 扫描预算约束。

筛选响应的 `scan` 包含 `scanned_messages`、`matched_messages`、`status`、`complete`。`complete=false` 表示扫描提前达到上限，空结果不代表整个 Topic 都不存在匹配；`truncated=true` 也可能表示返回行数、响应大小或扫描范围受限。`cell_char_limit` 默认 200、最多 65536；按确切分区和 offset 定位到同一消息后，使用 `cell_char_offset` 和返回单元格中的 `next_offset` 展开正文。全局正文展开说明不代表每个工具都支持窗口参数，具体以该工具 schema 为准。

`read_committed=true` 使用 librdkafka 原生事务隔离，隐藏未提交与已中止事务记录，不会提交消费位点；默认 false 保持原有 `read_uncommitted` 行为。精确筛选和隔离为新增可选驱动协议；旧驱动仍可加载，但请求其不支持的能力时返回 `UNSUPPORTED_CAPABILITY`，不会默默忽略筛选或隔离参数。新版 Kafka 驱动须和包含这些协议的主程序/MCP 配套构建；公开分发前按发版流程设置匹配的最低主程序版本。

`consumer_groups` 的每个分区返回 `beginning_offset`、`end_offset`、`committed_offset`、`lag`、`lag_reason`、`error`。位点与 lag 使用十进制字符串，避免客户端 JSON 数字精度损失。无提交、watermark 缺失、提交位点越界或查询失败时 lag 为 null，`lag_reason` 提供稳定原因；lag 统计 offset 位置，压缩日志或事务记录下不等于消息条数。以上只适用于 Kafka，不改变 MySQL、PostgreSQL、Doris、Redis 和 Elasticsearch 的查询行为。

工具公共使用说明统一由 MCP 初始化响应的 `instructions` 提供。平铺 `tools/list` 和 `plugin_tools` 均只返回该工具的用途、参数及特殊限制；六类驱动均使用同一份描述来源。旧客户端进程需要断开重连才能加载更新后的 schema 和实现。

本轮本地验证覆盖六类驱动的授权与发现、MCP 的 stdio/HTTP 传输，以及打包后六类驱动加载。Kafka 另行编译、签名打包并验证实际 Dev 安装路径加载；本地 mock 覆盖消息读取、筛选、预算、缓存/取消和原生隔离配置。真实 broker 的时间戳索引、提交/中止事务可见性及认证/TLS 尚需独立实库验证，不能由 mock 测试替代。

## Milvus 实体与向量查询

Milvus 的授权范围使用数据库名。通过 `list_databases` 选择已授权数据库，通过 `list_tables` 获取 Collection，再用 `describe_table` 获取主键、字段类型和向量维度。`get_schema_context` 复用同一元数据链路。

`execute_milvus_request` 使用 `connection_id`、`database`、准确的 `collection`、`operation` 和 JSON 字符串 `body`。操作包括 `query`、`get` 和 `search`。Query 支持 Milvus 筛选表达式、字段选择和分页，Get 使用 `id` 读取实体，Search 使用 `data` 中的单个向量或 `ids` 中的单个主键，并可指定 `annsField` 和 `searchParams`。Search-by-ID 取决于服务端版本。

`max_rows` 默认 100，并受 MCP 策略上限约束。Query/Search 的 `offset + limit` 必须小于 16384。Get 的 ID 数量受同一行数上限约束。每次 Search 处理一个查询，分组搜索仅支持 `groupSize=1`。响应保留原生 JSON `body`、距离和向量数据，并提供 `returned_entities`；超出字节预算时应减少行数或字段。大整数主键使用十进制字符串。

库名和 Collection 名与选择器绑定，JSON 中的同名参数不能覆盖它们。驱动执行层仅接受上述三条读取路径。新版 MCP 与 Milvus 驱动需一起安装，客户端重连后可发现新工具。实库只读验收可运行 `scripts/test-mcp-milvus.py --help` 查看参数，该脚本使用已授权连接和已保存凭据。
