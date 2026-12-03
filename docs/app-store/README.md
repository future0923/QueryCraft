# App Store 审核材料

## 2026-12-03 审核记录

- macOS 0.1.18（28）提交后，Apple 将版本标记为「二进制文件无效」。邮件列出两条 `ITMS-91061`，分别涉及 Kafka 驱动内的 `libcrypto.3.dylib` 和 `librdkafka.1.dylib`。同批提交的四个购买项目和订阅群组在审核详情中显示「可供审核」。
- macOS 0.1.18（31）修复了上述 SDK 清单，已在原提交中替换构建 28。Apple 回执显示 App、四个购买项目和订阅群组全部等待审核。审核通过后手动发布。[macOS 提交记录](https://appstoreconnect.apple.com/apps/6832782588/distribution/reviewsubmissions/details/11f2bc29-18df-416a-bca0-749febce1f98)
- iPhone 和 iPad 共用的 0.1.18（32）已于北京时间 09:28 提交审核，审核后手动发布。[iOS 提交记录](https://appstoreconnect.apple.com/apps/6832782588/distribution/reviewsubmissions/details/846e8165-d8c2-4c23-86a5-1d464648af76) · [商店文案和审核说明](ios-zh-Hans.json)
- 移动版商店截图来自独立模拟器和本地 PostgreSQL 演示库，含 SQL 查询、iPhone 查找和 iPad 订单分栏。后台已上传[中屏 iPhone](screenshots/ios)、[大屏 iPhone](screenshots/ios-large) 和 [13 英寸 iPad](screenshots/ipad) 三种规格，每种两张。

## 2026-12-02 Mac 候选版

Mac App Store 版本为 **0.1.18（28）**，App ID 为 `6832782588`。归档来自 `v0.1.18`（`de11ef4`）。Universal 安装包位于 `.build/mac-store-0.1.18-28/export/QueryCraft.pkg`，100,223,911 字节，SHA-256 为 `2b18200478264fe5c5c16231a88dd5728a4407864a78b752bfe327f52711420f`。分发签名、profile、双架构依赖和七类驱动通过本地校验。

- Apple 已处理构建 28。完成标准加密及不在法国分发的申报后，构建已关联到 macOS 0.1.18 审核草稿。Xcode 上传成功，另报告 18 条 dSYM 警告，部分内置组件的崩溃栈可能缺少符号。[Apple 构建记录](https://appstoreconnect.apple.com/apps/6832782588/testflight/macos/acb561ca-5dd3-4780-9812-a37b2dbbbf46)
- 商店已保存两张 2880 × 1800 原生操作截图。独立 PostgreSQL 有 32 行演示订单，筛选 `id > 12` 后显示 20 行，在结果中查找“待处理”有 4 处匹配。客户查询返回 8 行，查找“年度”有 3 处匹配，两张图均实际点按了下一处。审核备注另提供可从外网访问的只读演示库，已实际查询 `classicmodels.products`，返回 110 条。
- 内购审核图位于 `review/sync-plans.jpg`，展示 Mac 版原生购买页面。通过 Apple 本地 StoreKit 环境加载四档商品和价格，未发起购买。
- 官网隐私政策、生产与独立沙盒授权服务已经部署。两处服务二进制 SHA-256 均为 `b2c14289789e48f78cff7e30d1051fff0a3147c275c9d69f0e29ad792f9595b4`，部署后已核对健康检查及隐私政策。
- 免费主程序选择 174 个发行地区，含中国大陆，排除法国。已发布 App 隐私标签，已保存年龄分级、开发工具类别、内容版权声明，以及中国大陆安全评估和 AIGC 声明。欧盟 DSA 联系方式待本人验证。中国大陆 App 备案正在阿里云上传资料阶段。最终送审和发布由账户持有人手动执行。
- iPhone 定向分发修复版为 0.1.18（29）。iPhone 真机和两种模拟器已从设置入口验证同步分类开关、退出重进、进程重启与草稿历史返回。该真机安装与 Mac 构建分开编号。
- macOS 草稿共有六项，包含 App、永久内购、一个订阅群组与三个自动续期订阅，Apple 后台已启用最终提交按钮。四个付费项目均已添加审核截图及英文使用步骤。Apple 要求已批准的二进制包含相应 StoreKit API，当前后台拒绝关闭“简化购买”，首版获批后需再核对。

- Mac 商店客户端按已验证的 StoreKit AppTransaction 环境选择独立授权服务和 Ed25519 公钥。沙盒公钥由旧机原测试包和服务配置副本交叉核对。独立签名 Dev 查询了真实沙盒的账户状态，服务端响应通过对应公钥验签。TestFlight 安装与交易仍需单独验证。
- Mac 商店客户端 36 项计费测试通过。隔离 StoreKit 宿主复测四档购买、恢复与退款，以及三档订阅续期与到期。第一次购买测试未通过，拆开异步购买调用与测试断言后，四档单独复测和整套复测通过。ARM Mac 的签名 App Sandbox 探针验证七类驱动加载、SSH 原生组件、MCP 本地 HTTP 鉴权和停止、未授权文件拒读及隔离书签生命周期。构建 28 内的签名 SSH 插件另通过本机回环服务器实测，包括普通及加密私钥认证和 SFTP 往返 SHA-256 核对。商店沙盒内的外部文件选择、SSH agent、配置 Include、SFTP 目标目录授权仍待验收。
- 新版授权服务接受较旧的无 token 交易证明时，要求 Apple 当前签名交易已绑定当前账户。仍未绑定的购买可通过 StoreKit 恢复本地商店版权益，客户端给出人工核实入口。客服不得仅依据交易号或签名交易原文绑定账户。没有完成独立归属核实的交易继续保留原状。

## 文案与后台

- `macos-zh-Hans.json`：中文商店文案，不保存审核联系人的私人姓名和电话号码。
- `review-notes-en.txt`：英文功能入口、收费边界、沙盒权限和 MCP 运行方式说明。包含对审核人员开放的只读演示连接与复核步骤。
- 联系人已经在 App Store Connect 保存；发布方式保持手动。
- 截图必须取自真实原生界面，使用隔离演示数据；不得使用官网概念图或在图上伪造购买成功。建议展示查询和结果、连接分组、MCP 权限、同步购买四个场景，采用后台接受的 1440×900 或 2880×1800 尺寸。上传前逐张检查个人信息、截断、状态与当前代码一致性。

## 隐私填写依据

当前应用不能声明“完全不收集数据”。以下是源码和服务隐私政策对应的核对依据，最终答案需覆盖同一 App 记录内所有平台，而非只看 Mac。

| 数据 | 实际用途与边界 | 标签核对 |
| --- | --- | --- |
| iCloud 账户标识的单向哈希、appAccountToken | 授权服务关联跨设备权益和试用；仍能关联同一账户 | 用户 ID；App 功能；与用户关联；不用于追踪 |
| App Store 交易号、方案、有效期和退款状态 | 验证购买与恢复同步权益 | 购买记录；App 功能；与用户关联；不用于追踪 |
| 数据库配置、查询、代码片段、密码 | 本地保存；启用同步后存入用户的 CloudKit 私有数据库，密码采用加密字段 | 按 Apple 对 CloudKit 和开发者可访问数据的定义核对，不能把这些描述为上传到授权服务器 |
| 数据库结果和 SSH 服务器内容 | 直接连接用户所选服务器；MCP 只向用户明确授权的客户端返回结果 | 核对第三方客户端行为，不宣称第三方也“不收集” |
| 请求访问日志/IP | 公开隐私政策说明用于安全和故障排查 | 需核对实际服务日志的留存及账户关联，再完成相应标签 |
| 官网邮箱、设备名称、安装标识 | 官网授权与旧授权关联路径存在 | 根据商店实际可进入的路径及同 App 的 iOS 行为评估，不能照搬官网字段也不能漏报 |

不收集银行卡号；App Store 付款由 Apple 处理。账户哈希用于持续识别账户，不能因为“哈希过”就当成匿名数据。未发现广告追踪用途。隐私政策：<https://querycraft.debug-tools.cc/privacy>。

## 加密与合规核对

包内有 libssh2、OpenSSL 等密码库，不能选择“仅使用 Apple 操作系统提供的加密”。整理实际用途：数据库 TLS、SSH、HTTPS 授权请求、Apple CloudKit 加密字段、签名验证。是否需要出口合规文件应按 Apple 问卷的适用情形确认，不能为了跳过问卷直接写 `ITSAppUsesNonExemptEncryption=false`。

2026-11-23 已查看中国大陆安全评估和 AIGC 服务声明问卷，2026-12-02 已完成两项声明并在后台确认生效。QueryCraft 的 MCP 是用户授权的工具接口，不等于应用内提供生成式 AI 服务。不要仅凭首页通用提醒认定必须提交某种备案，也不要代填未经确认的法律声明。欧盟 DSA 交易商资料与地区范围仍需核对。

## 归档与送审门禁（历史记录）

- 归档命令及签名/架构验证见 `QueryCraftStore/README.md`。
- 上次 2026-11-16 Universal 归档因 `WorkspaceRawDeflater` 访问级别错误失败；当前提交已修正该问题。本轮从当前提交重新归档，旧失败日志保留，不冒充已有通用 Release 成品。
- 本地通过不等于 Apple 上传校验或审核通过。导出后记录来源提交、包 SHA-256、架构、分发签名、profile、内置组件及验证报告。
- 2026-11-23 通用 Release 归档、商店导出及本地分发验证完成：`.build/mac-store-release-20261123/export/QueryCraft.pkg`，98,649,471 字节；SHA-256 `40826ed17511eb54ef638a2753777420d6f8fba53ebc9c784fb034dcc7dcf89a`。来源 `252a4999de9832256618a55598abdc54b0d1229b`，归档启动时工作树干净。完整清单在同目录上级 `release-manifest.json`；未上传、未送审。
- 送审前必须解决无 appAccountToken 的购买归属处理、TestFlight/Sandbox 与生产授权服务路由、正式 Server API 验证，以及未完成的 SSH/SFTP 外部文件沙盒验收。
- ARM 真机、iPad 真机仍单列验收。截图、内购审核截图、演示资料及隐私/年龄/加密/地区声明齐备后再提交审核。

## Apple 参考

- [隐私标签定义](https://developer.apple.com/app-store/app-privacy-details/)
- [截图规格](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/)
- [出口合规说明](https://developer.apple.com/help/app-store-connect/manage-app-information/overview-of-export-compliance/)
- [加密文稿适用情况](https://developer.apple.com/help/app-store-connect/reference/app-information/export-compliance-documentation-for-encryption/)

## 阿里云 App 备案准备

用户于 2026-11-23 确认服务器使用阿里云，`debug-tools.cc` 已完成网站备案，尚未办理 App 备案。沿用原备案主体新增 App，不能把网站备案号填成 App 备案号；服务器地区、主体一致性与接入资格以备案系统核验为准。

- App 名称：QueryCraft。
- iOS Bundle ID：`io.github.future0923.QueryCraft.Mobile`；Apple App ID：`6832782588`。
- 已知授权服务域名：`querycraft.debug-tools.cc`，其余 App 实际访问的服务按接入商要求补充。
- 业务说明草稿：数据库与 SSH 管理客户端，用户连接自有服务器进行查询、编辑及导入导出；可选 iCloud 同步连接配置、保存的查询和代码片段；付费方案仅增加同步权益。
- 按阿里云当前 iOS 指南，准备发布证书公钥及 **SHA-1** 指纹，不套用 Android 的 MD5 字段。必须核对实际 iOS 分发证书，不使用 Mac Installer、Developer ID 或 Apple Development 证书替代。
- 个人身份、人脸、短信核验由用户本人完成；不在仓库保存身份证、手机号或云账号凭据。
- 已在阿里云确认原网站主体及 `debug-tools.cc` 备案记录。用户完成短信验证后，基础校验和云服务资格通过，创建“有主体新增互联网信息服务”草稿。已填写图标、名称、软件开发分类、简体中文、真实功能与收费说明、后台域名、匹配域名解析的 ECS 实例，以及 iOS Bundle ID、公钥和 SHA-1，完成 App 信息页并进入上传资料步骤。等待用户本人上传或复用最新有效身份证并完成人脸核验；尚未提交备案。
- 页面对个人主体的备注给出“可能涉及企业、行业等信息”提示，未阻止进入资料上传。仍保留真实收费描述，不通过删改收费事实规避提示；正式提交前需要核对个人主体与该业务的适用要求。
- 现有 iOS TestFlight IPA 的真实签名 leaf 已与其分发 profile 证书逐字节核对一致；本机 `.build/app-store-review-20261123/ios-signing-reference/` 保存公开证书、公钥、SHA-1 与来源记录，不含私钥。最终 iOS 分发证书若变更，需要重新核对备案特征。
- Mac 是否被大陆备案字段阻止提交需单独核对，不因共用 App 记录有此字段就直接认定。

参考：[阿里云 App 备案入口](https://beian.aliyun.com/)、[个人 App 备案流程](https://help.aliyun.com/zh/icp-filing/basic-icp-service/getting-started/quick-sta-rt-for-icp-filing-for-personal-app)、[iOS 特征信息](https://help.aliyun.com/zh/icp-filing/basic-icp-service/user-guide/fill-in-app-feature-information)。
