import Foundation
import Observation

/// Categories follow storage dependencies: removing a connection also removes
/// its saved queries, so these records must share one scope.
enum CloudSyncScope: String, CaseIterable, Identifiable, Sendable {
    case connections, ssh, snippets, shell, transfer, preferences, mcp, drafts, history
    var id: String { rawValue }
    var title: String {
        switch self {
        case .connections: "数据库连接与查询"
        case .ssh: "SSH 连接"
        case .snippets: "代码片段"
        case .shell: "Shell 脚本"
        case .transfer: "传输任务与文件夹"
        case .preferences: "应用与视图偏好"
        case .mcp: "MCP 数据库权限"
        case .drafts: "SQL 草稿"
        case .history: "Elasticsearch 请求历史"
        }
    }
    var detail: String {
        switch self {
        case .connections: "连接、密码、分组及保存的查询"
        case .ssh: "账号、密码、私钥及跳板机"
        case .snippets: "保存的 SQL 代码片段"
        case .shell: "保存的脚本，不会自动执行"
        case .transfer: "任务配置，不包含执行中的任务"
        case .preferences: "外观、编辑器、表格和视图开关"
        case .mcp: "MCP 设置与数据库访问权限"
        case .drafts: "各设备保留独立副本，默认关闭"
        case .history: "请求文本，默认关闭"
        }
    }
    var available: Bool {
        #if os(iOS)
        ![Self.ssh, .shell, .mcp].contains(self)
        #else
        true
        #endif
    }
    static var available: [Self] { allCases.filter(\.available) }
    var defaultEnabled: Bool { self != .drafts && self != .history }
    var defaultsKey: String {
        switch self {
        case .drafts: "cloudSync.includeDrafts"
        case .history: "cloudSync.includeHistory"
        default: "cloudSync.scope.v1." + rawValue
        }
    }
    static func category(for kind: CloudLibraryKind) -> Self {
        switch kind {
        case .shell: .shell
        case .transferFolder, .transferTask: .transfer
        case .draft: .drafts
        case .esHistory: .history
        }
    }
    static func category(configuration name: String) -> Self? {
        if let (kind, _) = CloudLibraryKind.parse(name) { return category(for: kind) }
        if name.hasPrefix("mac.preferences.") || name.hasPrefix("mobile.preferences.") || name.hasPrefix("mac.view.") { return .preferences }
        if name.hasPrefix("mac.mcp.") { return .mcp }
        return nil
    }
}

@MainActor @Observable
final class CloudSyncOptions {
    static let shared = CloudSyncOptions()
    static let needsRefetchKey = "cloudSync.scopeNeedsRefetch"
    @ObservationIgnored let defaults: UserDefaults
    @ObservationIgnored var onScopeChange: (() -> Void)?
    private var selections: [CloudSyncScope: Bool]
    var syncDrafts: Bool { get { enabled(.drafts) } set { setEnabled(newValue, for: .drafts) } }
    var syncHistory: Bool { get { enabled(.history) } set { setEnabled(newValue, for: .history) } }
    let deviceID: UUID
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        selections = Dictionary(uniqueKeysWithValues: CloudSyncScope.allCases.map {
            ($0, defaults.object(forKey: $0.defaultsKey) as? Bool ?? $0.defaultEnabled)
        })
        deviceID = defaults.string(forKey: "cloudSync.deviceID").flatMap(UUID.init(uuidString:)) ?? UUID()
        defaults.set(deviceID.uuidString, forKey: "cloudSync.deviceID")
    }
    var selectedCount: Int { CloudSyncScope.available.filter { enabled($0) }.count }
    func enabled(_ scope: CloudSyncScope) -> Bool { scope.available && (selections[scope] ?? scope.defaultEnabled) }
    func setEnabled(_ enabled: Bool, for scope: CloudSyncScope) {
        guard scope.available, selections[scope] != enabled else { return }
        selections[scope] = enabled
        defaults.set(enabled, forKey: scope.defaultsKey)
        defaults.set(true, forKey: Self.needsRefetchKey)
        onScopeChange?()
    }
    func enabled(_ kind: CloudLibraryKind) -> Bool { enabled(CloudSyncScope.category(for: kind)) }
    func allows(_ key: CloudSyncKey, configurationName: String? = nil) -> Bool {
        switch key.entity {
        case .connection, .connectionGroup, .savedQuery: enabled(.connections)
        case .sshConnection: enabled(.ssh)
        case .snippet: enabled(.snippets)
        case .configuration:
            configurationName.flatMap(CloudSyncScope.category(configuration:)).map { enabled($0) } ?? false
        }
    }
}
