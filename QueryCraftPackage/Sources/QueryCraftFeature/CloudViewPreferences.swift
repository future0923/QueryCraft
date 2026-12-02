import Foundation

/// Only semantic visibility switches; window size, positions and local paths stay local.
@MainActor
struct CloudViewPreferences {
    let defaults: UserDefaults
    static let fields: [(name: String, key: String, fallback: Bool)] = [
        ("mac.view.v1.kafkaJSONTableEnabled", "kafkaJSONTableEnabled", true),
        ("mac.view.v1.sshShowsSidebar", "QueryCraftSSHTerminal.showsSidebar", true),
        ("mac.view.v1.sshShowsInspector", "QueryCraftSSHTerminal.showsInspector", true)
    ]
    @discardableResult
    func capture(into metadata: CloudSyncMetadataStore) throws -> Bool {
        let values = try Dictionary(uniqueKeysWithValues: Self.fields.map { field in
            (field.name, try JSONEncoder().encode(defaults.object(forKey: field.key) as? Bool ?? field.fallback))
        })
        let baseline = try Dictionary(uniqueKeysWithValues: Self.fields.map { ($0.name, try JSONEncoder().encode($0.fallback)) })
        let before = try metadata.configurations()
        try metadata.captureConfigurations(values, defaults: baseline, namespace: "viewPreferences")
        return values.contains { before[$0.key] != $0.value }
    }
    func apply(_ value: CloudSyncConfiguration) throws -> Bool {
        guard let field = Self.fields.first(where: { $0.name == value.name }) else { return false }
        defaults.set(try JSONDecoder().decode(Bool.self, from: value.payload), forKey: field.key)
        NotificationCenter.default.post(name: .cloudViewPreferencesChanged, object: nil)
        return true
    }
}
extension Notification.Name {
    static let cloudViewPreferencesChanged = Notification.Name("QueryCraftCloudViewPreferencesChanged")
}
