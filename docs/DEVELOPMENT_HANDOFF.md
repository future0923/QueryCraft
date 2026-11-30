# 新电脑接续开发

更新：2026-11-30。本次仅同步源码与审核材料，不发布客户端、驱动或服务端，也不提交 App Store 审核。

## 两个仓库都要拉取

```bash
git clone git@github.com:future0923/QueryCraft.git QueryCraftPublic
git clone git@github.com:future0923/QueryCraftMacOS.git QueryCraft
```

- `QueryCraftPublic`：当前 macOS/iOS/iPadOS 客户端、驱动、MCP、商店工程与审核材料。使用 `main`。
- `QueryCraft/LicenseServer`：当前 Go 授权服务和官网，包含账户级试用、Apple 交易验证与跨设备权益、爱猹收接入。使用 `main`；不要将这个历史仓库里的客户端代码当成最新客户端。
- 已有克隆先检查自己的工作区，再用 `git pull --ff-only` 更新，不覆盖新电脑上的未提交修改。

## 开发入口

- 客户端签名与 iOS 工程：`docs/APPLE_DISTRIBUTION.md`；Mac 商店生成、内置组件、归档与检查：`QueryCraftStore/README.md`。
- 服务端使用 Go 与独立 PostgreSQL；启动、开发签名密钥生成、环境变量和测试步骤见另一个仓库的 `LicenseServer/README.md`。开发和测试不能直接使用生产数据库。
- 审核文案、演示 SQL 和备案进度：`docs/app-store/`。当前付费同步验收边界：`docs/PAID_SYNC_PLAN.md`。这些是已记录进度，不代表云端最新审核状态。
- 提交、打 tag 或发版前阅读 `docs/RELEASE_PROCESS.md`。本次准备主程序 0.1.17 (27)、MCP 0.1.7 (8)、MySQL 1.0.13 (14)；Driver API 保持 5，其余驱动及 Skill/SSH 不变。仅推送源码和发布说明，未打 tag、未发布或替换线上组件；范围与验收见 `docs/releases/0.1.17.md`。

## Git 不包含的材料

以下材料仍需从旧电脑、已有安全备份或相应平台单独恢复，不得添加到 Git：

- 钥匙串中的签名私钥、对应证书、公证登录资料；仅有公开 `.cer` 不能恢复私钥。新电脑先登录 Xcode 团队账号，按实际签名需求导入加密 P12 或由 Xcode 管理开发签名；不随意撤销旧证书。
- App Store Server API `.p8`、爱猹收凭据、授权 Ed25519 私钥、生产/沙盒服务配置及 SMTP/数据库凭据。不能用新生成的开发密钥替换生产密钥。
- 旧电脑 `~/Library/Application Support/` 下的 `QueryCraftAppStore`、`QueryCraftWatchaPay`、`QueryCraftDeveloperID`、`QueryCraftSigning` 等任务配置目录需按实际需要安全迁移；目录存在不代表其中每项仍在使用。不要传到公开附件或聊天中。
- `.build/`、DerivedData、内置驱动及 SSH 的本地组装目录、已签名安装包与本地验证日志。可重建；商店包需要先按 `QueryCraftStore/README.md` 准备并核验双架构组件。

旧电脑的通用商店 Release 位于 `.build/mac-store-release-20261123/export/QueryCraft.pkg`，本地分发检查通过，未上传。包和验证记录不在 Git；其 SHA-256 已记录于 `docs/app-store/README.md`。需要保留该成品时单独安全复制。

## 尚未完成的事项

商店截图、部分隐私/年龄/合规材料、Apple 无账户 token 交易归属、TestFlight 与生产购买环境路由及正式 API 验收、ARM/iPad 和部分沙盒文件操作仍需继续验证。2026-11-23 备案草稿已到身份证/人脸核验，尚未记录后续完成结果。不能因代码推送完成就视为可正式收费发布或已送审。
