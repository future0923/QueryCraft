import Foundation

/// Shares the existing desktop field names; mobile-only layout stays in its own namespace.
@MainActor
final class MobileCloudConfigurationSync {
    let metadata: CloudSyncMetadataStore
    let preferences: MobilePreferences
    let editor: MobileEditorPreferences
    let options: CloudSyncOptions
    private var applying = false
    private let baseline: [String: Data]
    static let fields: [CloudPreference<MobilePreferences>] = [
        .raw("mac.preferences.v1.appearance", \.appearance),
        .value("mac.preferences.v1.dataGridFontFamily", \.dataGridFontFamily),
        .value("mac.preferences.v1.dataGridFontSize", \.dataGridFontSize),
        .value("mac.preferences.v1.tableDataPageSize", \.tableDataPageSize),
        .value("mac.preferences.v1.usesAlternatingTableRows", \.usesAlternatingTableRows),
        .value("mac.preferences.v1.formatsTimestamps", \.formatsTimestamps),
        .raw("mac.preferences.v1.tableNullDisplayStyle", \.nullStyle),
        .raw("mac.preferences.v1.tableEmptyStringDisplayStyle", \.emptyStringStyle),
        .value("mac.preferences.v1.dataExport", \.dataExport),
        .value("mobile.preferences.v1.showsColumnDetails", \.showsColumnDetails),
        .value("mobile.preferences.v1.showsInspectorDetails", \.showsInspectorDetails)
    ]
    static let editorFields: [CloudPreference<MobileEditorPreferences>] = [
        .value("mac.preferences.v1.editorColors", \.colors),
        .value("mac.preferences.v1.editorThemes", \.themes),
        .strings("mac.preferences.v1.editorANSIQuoteConnections", \.ansiQuoteConnections),
        .value("mac.preferences.v1.editorFontFamily", \.fontFamily),
        .value("mac.preferences.v1.editorFontSize", \.fontSize),
        .raw("mac.preferences.v1.editorIndentationStyle", \.indentationStyle),
        .value("mac.preferences.v1.editorIndentationWidth", \.indentationWidth),
        .raw("mac.preferences.v1.editorCompletionKey", \.completionKey),
        .raw("mac.preferences.v1.sqlKeywordCase", \.keywordCase)
    ]
    init(metadata: CloudSyncMetadataStore, preferences: MobilePreferences, editor: MobileEditorPreferences, options: CloudSyncOptions = .shared) throws {
        self.options = options
        self.metadata = metadata; self.preferences = preferences; self.editor = editor
        let suite = "QueryCraft.MobilePreferenceDefaults." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let pref = MobilePreferences(defaults: defaults), ed = MobileEditorPreferences(defaults: defaults)
        baseline = try Dictionary(uniqueKeysWithValues: Self.fields.map { ($0.name, try $0.read(pref)) }
            + Self.editorFields.map { ($0.name, try $0.read(ed)) })
    }
    func prepare() throws {
        guard !applying, options.enabled(CloudSyncScope.preferences) else { return }
        try metadata.captureConfigurations(Dictionary(uniqueKeysWithValues:
            try Self.fields.map { ($0.name, try $0.read(preferences)) }
                + Self.editorFields.map { ($0.name, try $0.read(editor)) }), defaults: baseline, namespace: "mobilePreferences")
    }
    func apply(_ values: [CloudSyncConfiguration]) throws {
        guard options.enabled(CloudSyncScope.preferences) else { return }
        try prepare(); applying = true; defer { applying = false }
        for value in values where !value.name.hasPrefix("library.v1.") {
            if let pending = try metadata.outboxEntry(for: .init(entity: .configuration, id: value.id)), pending.changedAt > value.modifiedAt { continue }
            if let field = Self.fields.first(where: { $0.name == value.name }) {
                try field.apply(preferences, value.payload)
                try metadata.rememberConfiguration(.init(name: value.name, payload: field.read(preferences)))
            } else if let field = Self.editorFields.first(where: { $0.name == value.name }) {
                try field.apply(editor, value.payload)
                try metadata.rememberConfiguration(.init(name: value.name, payload: field.read(editor)))
            }
        }
    }
}
