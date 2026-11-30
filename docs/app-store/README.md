# Mac App Store 审核材料

更新：2026-11-23。目标为 `0.1.16 (26)`，App ID `6832782588`，Bundle ID `io.github.future0923.QueryCraft.Mobile`。一个 Universal 包包含 Intel 与 Apple Silicon；与 iOS 共用商品。此目录是审核准备材料，不表示已上传或已通过审核。

## 文案与后台

- `macos-zh-Hans.json`：中文商店文案，不保存审核联系人的私人姓名和电话号码。
- `review-notes-en.txt`：英文功能入口、收费边界、沙盒权限和 MCP 运行方式说明。上传前应结合实际验收补充可访问的演示服务器或演示附件，不能把本机 localhost 当成审核员可访问的服务器。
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

2026-11-23 已查看中国大陆安全评估和 AIGC 服务声明问卷：分别询问是否提供须评估的功能、是否提供 AIGC 服务，尚未提交声明。QueryCraft 的 MCP 是用户授权的工具接口，不等于应用内提供生成式 AI 服务。不要仅凭首页通用提醒认定必须提交某种备案，也不要代填未经确认的法律声明。欧盟 DSA 交易商资料与地区范围仍需核对。

## 归档与送审门禁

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
