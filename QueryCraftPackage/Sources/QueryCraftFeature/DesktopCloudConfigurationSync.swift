import Foundation

@MainActor
final class DesktopCloudConfigurationSync {
    let metadata: CloudSyncMetadataStore
    let preferences: ApplicationPreferences
    let policyStore: MCPPolicyStore
    let views: CloudViewPreferences
    let options: CloudSyncOptions
    private var applying = false
    private let defaultPreferences: [String: Data]

    init(metadata: CloudSyncMetadataStore, preferences: ApplicationPreferences, policyStore: MCPPolicyStore, viewDefaults: UserDefaults = .standard, options: CloudSyncOptions = .shared) {
        self.options = options
        self.views = CloudViewPreferences(defaults: viewDefaults)
        self.metadata = metadata; self.preferences = preferences; self.policyStore = policyStore
        let suite = "QueryCraft.CloudPreferenceDefaults." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        let baseline = ApplicationPreferences(userDefaults: defaults)
        defaultPreferences = Dictionary(uniqueKeysWithValues: ApplicationPreferences.cloudPreferences.compactMap { field in
            (try? field.read(baseline)).map { (field.name, $0) }
        })
        defaults.removePersistentDomain(forName: suite)
    }

    func capturePreferences() throws {
        guard !applying, options.enabled(CloudSyncScope.preferences) else { return }
        try metadata.captureConfigurations(Dictionary(uniqueKeysWithValues:
            try ApplicationPreferences.cloudPreferences.map { ($0.name, try $0.read(preferences)) }), defaults: defaultPreferences, namespace: "preferences")
    }

    func prepare() throws {
        try capturePreferences()
        if options.enabled(CloudSyncScope.preferences) { try views.capture(into: metadata) }
        if options.enabled(CloudSyncScope.mcp) { try policyStore.withLockedPolicy { policy in try capturePolicy(policy) } }
    }

    private func capturePolicy(_ policy: MCPPolicy) throws {
        let known = Set(try metadata.configurations().keys)
        let modified = (try? FileManager.default.attributesOfItem(atPath: policyStore.url.path)[.modificationDate] as? Date) ?? .now
        try metadata.captureConfigurations(MCPCloudConfiguration.values(policy, knownNames: known),
            defaults: MCPCloudConfiguration.values(MCPPolicy(), knownNames: known), namespace: "mcp", changedAt: modified)
    }

    func value(for id: UUID) throws -> CloudSyncConfiguration? {
        try metadata.configurations().map { CloudSyncConfiguration(name: $0.key, payload: $0.value) }.first { $0.id == id }
    }

    func keys() throws -> [CloudSyncKey] {
        try metadata.activeConfigurationNames().map { .init(entity: .configuration, id: CloudSyncConfiguration(name: $0, payload: Data()).id) }
    }

    func apply(_ values: [CloudSyncConfiguration]) throws {
        let values = values.filter { options.allows(.init(entity: .configuration, id: $0.id), configurationName: $0.name) }
        guard !values.isEmpty else { return }
        // Capture edits made while CloudKit was fetching before applying remote
        // values. Main-actor setters and the MCP file lock serialize this merge.
        try capturePreferences()
        if options.enabled(CloudSyncScope.preferences) { try views.capture(into: metadata) }
        applying = true
        defer { applying = false }
        for value in values where !value.name.hasPrefix("library.v1.") && !value.name.hasPrefix(MCPCloudConfiguration.prefix) {
            guard try shouldApply(value) else { continue }
            if let field = ApplicationPreferences.cloudPreferences.first(where: { $0.name == value.name }) {
                try field.apply(preferences, value.payload)
                // Remember the validated local representation, avoiding echo if
                // a platform clamps a value or doesn't have the selected font.
                try metadata.rememberConfiguration(.init(name: value.name, payload: field.read(preferences)))
            } else {
                _ = try views.apply(value)
                try metadata.rememberConfiguration(value)
            }
        }
        let mcp = values.filter { $0.name.hasPrefix(MCPCloudConfiguration.prefix) }
        let timeoutChanged = values.contains { $0.name == "mac.preferences.v1.queryTimeout" }
        guard !mcp.isEmpty || timeoutChanged else { return }
        try policyStore.withLockedPolicy { policy in
            if options.enabled(CloudSyncScope.mcp) { try capturePolicy(policy) }
            var updated = policy
            var accepted: [CloudSyncConfiguration] = []
            for value in mcp where try shouldApply(value) {
                _ = try MCPCloudConfiguration.apply(name: value.name, payload: value.payload, to: &updated)
                accepted.append(value)
            }
            updated.inheritedQueryTimeoutSeconds = preferences.queryTimeout.duration.map { Int($0.components.seconds) } ?? 0
            try updated.validate()
            if policy != updated { try policyStore.writeLocked(updated) }
            for value in accepted { try metadata.rememberConfiguration(value) }
        }
    }

    private func shouldApply(_ value: CloudSyncConfiguration) throws -> Bool {
        let key = CloudSyncKey(entity: .configuration, id: value.id)
        return try metadata.outboxEntry(for: key).map { $0.changedAt <= value.modifiedAt } ?? true
    }
}
