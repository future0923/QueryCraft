import Foundation
import GRDB
import Testing
@testable import QueryCraftMobileProof

@MainActor struct MobileCloudConfigurationTests {
    @Test func commonFieldsApplyThroughLiveSettersAndKeepDeviceDefaultsQuiet() throws {
        let suite = "MobileCloudConfigurationTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let db = try DatabaseQueue(); try db.write { try CloudSyncMetadataStore.createTables(in: $0) }
        let metadata = CloudSyncMetadataStore(writer: db)
        let preferences = MobilePreferences(defaults: defaults), editor = MobileEditorPreferences(defaults: defaults)
        let bridge = try MobileCloudConfigurationSync(metadata: metadata, preferences: preferences, editor: editor)
        preferences.onCloudConfigurationChange = { try? bridge.prepare() }
        editor.onCloudConfigurationChange = { try? bridge.prepare() }
        try bridge.prepare(); #expect(try metadata.outbox().isEmpty)
        func value<T: Encodable>(_ name: String, _ payload: T) throws -> CloudSyncConfiguration {
            .init(name: "mac.preferences.v1." + name, payload: try JSONEncoder().encode(payload), modifiedAt: .now.addingTimeInterval(1))
        }
        try bridge.apply([value("appearance", "dark"), value("editorFontSize", 17.0), value("editorIndentationWidth", 2), value("tableDataPageSize", 500), value("tableNullDisplayStyle", "lowercase")])
        #expect(preferences.appearance == .dark)
        #expect(editor.fontSize == 17 && editor.indentationWidth == 2)
        #expect(preferences.tableDataPageSize == 500)
        try bridge.prepare(); #expect(try metadata.outbox().isEmpty)
        #expect(MobileEditorPreferences(defaults: defaults).fontSize == 17)
        editor.fontSize = 16
        #expect(try metadata.outbox().count == 1)
        #expect(try metadata.configurations()["mac.preferences.v1.editorFontSize"] == JSONEncoder().encode(16.0))
        try bridge.apply([value("startupBehavior", "unsupported")])
        #expect(try metadata.configurations()["mac.preferences.v1.startupBehavior"] == nil)
    }

    @Test func disabledPreferenceScopeKeepsLocalValuesUntilReenabled() throws {
        let suite = "MobileCloudConfigurationTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite)); defer { defaults.removePersistentDomain(forName: suite) }
        let db = try DatabaseQueue(); try db.write { try CloudSyncMetadataStore.createTables(in: $0) }
        let options = CloudSyncOptions(defaults: defaults), preferences = MobilePreferences(defaults: defaults)
        let metadata = CloudSyncMetadataStore(writer: db)
        let bridge = try MobileCloudConfigurationSync(metadata: metadata, preferences: preferences,
            editor: MobileEditorPreferences(defaults: defaults), options: options)
        try bridge.prepare()
        let remote = CloudSyncConfiguration(name: "mac.preferences.v1.appearance", payload: Data("\"dark\"".utf8), modifiedAt: .now.addingTimeInterval(2))
        options.setEnabled(false, for: .preferences)
        try bridge.apply([remote]); #expect(preferences.appearance == .system)
        #expect(try metadata.outbox().isEmpty)
        options.setEnabled(true, for: .preferences)
        try bridge.apply([remote]); #expect(preferences.appearance == .dark)
    }

    @Test func unsupportedValuesFailWithoutReplacingUnrelatedPreferences() throws {
        let suite = "MobileCloudConfigurationTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite)); defer { defaults.removePersistentDomain(forName: suite) }
        let db = try DatabaseQueue(); try db.write { try CloudSyncMetadataStore.createTables(in: $0) }
        let preferences = MobilePreferences(defaults: defaults), editor = MobileEditorPreferences(defaults: defaults)
        let bridge = try MobileCloudConfigurationSync(metadata: .init(writer: db), preferences: preferences, editor: editor)
        #expect(throws: (any Error).self) {
            try bridge.apply([.init(name: "mac.preferences.v1.appearance", payload: Data("\"unknown\"".utf8))])
        }
        #expect(preferences.appearance == .system && editor.fontSize == 15)
    }
}
