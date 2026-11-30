import AppKit
import Observation

@MainActor
@Observable
public final class ApplicationPreferences {
    public static let shared = ApplicationPreferences(
        userDefaults: .standard,
        appliesApplicationAppearance: true
    )

    @ObservationIgnored var onCloudConfigurationChange: (() -> Void)?

    var applicationLanguage: ApplicationLanguage {
        didSet {
            defer { onCloudConfigurationChange?() }
            defaults.set(
                applicationLanguage.rawValue,
                forKey: Key.applicationLanguage
            )
            applicationLanguage.apply(to: defaults)
        }
    }

    var startupBehavior: ApplicationStartupBehavior {
        didSet {
            defer { onCloudConfigurationChange?() }
            defaults.set(startupBehavior.rawValue, forKey: Key.startupBehavior)
        }
    }

    var appearance: ApplicationAppearance {
        didSet {
            defer { onCloudConfigurationChange?() }
            defaults.set(appearance.rawValue, forKey: Key.appearance)
            applyApplicationAppearance()
        }
    }

    var automaticallyChecksForUpdates: Bool {
        didSet {
            defer { onCloudConfigurationChange?() }
            defaults.set(
                automaticallyChecksForUpdates,
                forKey: Key.automaticallyChecksForUpdates
            )
        }
    }

    var editorColors: EditorColorSettings {
        didSet {
            defer { onCloudConfigurationChange?() }
            if let data = try? JSONEncoder().encode(editorColors) {
                defaults.set(data, forKey: Key.editorColors)
            }
        }
    }

    var editorThemes: [SavedEditorTheme] {
        didSet {
            defer { onCloudConfigurationChange?() }
            if let data = try? JSONEncoder().encode(editorThemes) {
                defaults.set(data, forKey: Key.editorThemes)
            }
        }
    }
    var editorANSIQuoteConnections: Set<String> {
        didSet {
            defer { onCloudConfigurationChange?() }
            defaults.set(Array(editorANSIQuoteConnections).sorted(), forKey: Key.editorANSIQuoteConnections) }
    }

    func sqlHighlightContext(for configuration: DatabaseConnectionConfiguration) -> SQLHighlightContext {
        .init(databaseType: configuration.databaseType,
              ansiQuotes: editorANSIQuoteConnections.contains(SQLHighlightContext.connectionKey(configuration)))
    }

    var editorFontFamily: String {
        didSet {
            defer { onCloudConfigurationChange?() }
            defaults.set(editorFontFamily, forKey: Key.editorFontFamily)
        }
    }

    var editorFontSize: Double {
        didSet {
            defer { onCloudConfigurationChange?() }
            let validValue = Self.clamped(
                editorFontSize.rounded(),
                to: 11...18
            )
            guard validValue == editorFontSize else {
                editorFontSize = validValue
                return
            }
            defaults.set(editorFontSize, forKey: Key.editorFontSize)
        }
    }

    var dataGridFontFamily: String {
        didSet {
            defer { onCloudConfigurationChange?() }
            defaults.set(dataGridFontFamily, forKey: Key.dataGridFontFamily)
        }
    }

    var dataGridFontSize: Double {
        didSet {
            defer { onCloudConfigurationChange?() }
            let validValue = Self.clamped(
                dataGridFontSize.rounded(),
                to: 11...18
            )
            guard validValue == dataGridFontSize else {
                dataGridFontSize = validValue
                return
            }
            defaults.set(dataGridFontSize, forKey: Key.dataGridFontSize)
        }
    }

    var editorIndentationStyle: EditorIndentationStyle {
        didSet {
            defer { onCloudConfigurationChange?() }
            defaults.set(
                editorIndentationStyle.rawValue,
                forKey: Key.editorIndentationStyle
            )
        }
    }

    var editorIndentationWidth: Int {
        didSet {
            defer { onCloudConfigurationChange?() }
            guard Self.supportedIndentationWidths.contains(
                editorIndentationWidth
            ) else {
                editorIndentationWidth = 4
                return
            }
            defaults.set(
                editorIndentationWidth,
                forKey: Key.editorIndentationWidth
            )
        }
    }

    var editorCompletionKey: EditorCompletionKey {
        didSet {
            defer { onCloudConfigurationChange?() }
            defaults.set(
                editorCompletionKey.rawValue,
                forKey: Key.editorCompletionKey
            )
        }
    }

    var sqlKeywordCase: SQLKeywordCase {
        didSet {
            defer { onCloudConfigurationChange?() }
            defaults.set(sqlKeywordCase.rawValue, forKey: Key.sqlKeywordCase)
        }
    }

    var queryTimeout: QueryTimeoutOption {
        didSet {
            defer { onCloudConfigurationChange?() }
            defaults.set(queryTimeout.rawValue, forKey: Key.queryTimeout)
        }
    }

    var queryResultRowLimit: QueryResultRowLimit {
        didSet {
            defer { onCloudConfigurationChange?() }
            defaults.set(
                queryResultRowLimit.rawValue,
                forKey: Key.queryResultRowLimit
            )
        }
    }

    var confirmsDangerousSQL: Bool {
        didSet {
            defer { onCloudConfigurationChange?() }
            defaults.set(
                confirmsDangerousSQL,
                forKey: Key.confirmsDangerousSQL
            )
        }
    }

    var tableDataPageSize: Int {
        didSet {
            defer { onCloudConfigurationChange?() }
            defaults.set(tableDataPageSize, forKey: Key.tableDataPageSize)
        }
    }

    var usesAlternatingTableRows: Bool {
        didSet {
            defer { onCloudConfigurationChange?() }
            defaults.set(
                usesAlternatingTableRows,
                forKey: Key.usesAlternatingTableRows
            )
        }
    }

    var showsSQLColumnComments: Bool {
        didSet {
            defer { onCloudConfigurationChange?() }
            defaults.set(showsSQLColumnComments, forKey: Key.showsSQLColumnComments) }
    }

    var showsSQLInspectorColumnComments: Bool {
        didSet {
            defer { onCloudConfigurationChange?() }
            defaults.set(showsSQLInspectorColumnComments, forKey: Key.showsSQLInspectorColumnComments) }
    }

    var showsSQLColumnTypes: Bool {
        didSet {
            defer { onCloudConfigurationChange?() }
            defaults.set(showsSQLColumnTypes, forKey: Key.showsSQLColumnTypes) }
    }

    var formatsTimestamps: Bool {
        didSet {
            defer { onCloudConfigurationChange?() }
            defaults.set(formatsTimestamps, forKey: Key.formatsTimestamps)
        }
    }

    var tableNullDisplayStyle: TableNullDisplayStyle {
        didSet {
            defer { onCloudConfigurationChange?() }
            defaults.set(
                tableNullDisplayStyle.rawValue,
                forKey: Key.tableNullDisplayStyle
            )
        }
    }

    var tableEmptyStringDisplayStyle: TableEmptyStringDisplayStyle {
        didSet {
            defer { onCloudConfigurationChange?() }
            defaults.set(
                tableEmptyStringDisplayStyle.rawValue,
                forKey: Key.tableEmptyStringDisplayStyle
            )
        }
    }

    var copyIncludesColumnNames: Bool {
        didSet {
            defer { onCloudConfigurationChange?() }
            defaults.set(
                copyIncludesColumnNames,
                forKey: Key.copyIncludesColumnNames
            )
        }
    }

    var automaticallyResolvesVisibleRedisKeyTypes: Bool {
        didSet {
            defer { onCloudConfigurationChange?() }
            defaults.set(
                automaticallyResolvesVisibleRedisKeyTypes,
                forKey: Key.automaticallyResolvesVisibleRedisKeyTypes
            )
        }
    }

    var redisVisibleKeyTypeBatchSize: Int {
        didSet {
            defer { onCloudConfigurationChange?() }
            guard Self.supportedRedisVisibleKeyTypeBatchSizes.contains(
                redisVisibleKeyTypeBatchSize
            ) else {
                redisVisibleKeyTypeBatchSize = 50
                return
            }
            defaults.set(
                redisVisibleKeyTypeBatchSize,
                forKey: Key.redisVisibleKeyTypeBatchSize
            )
        }
    }

    var dataExport: WorkspaceDataExportPreferences {
        didSet {
            defer { onCloudConfigurationChange?() }
            guard dataExport.isValid else {
                dataExport = oldValue
                return
            }
            if let data = try? JSONEncoder().encode(dataExport) {
                defaults.set(data, forKey: Key.dataExport)
            }
        }
    }

    private let defaults: UserDefaults
    private let appliesApplicationAppearance: Bool

    init(
        userDefaults: UserDefaults,
        appliesApplicationAppearance: Bool = false
    ) {
        defaults = userDefaults
        dataExport = userDefaults.data(forKey: Key.dataExport)
            .flatMap { try? JSONDecoder().decode(WorkspaceDataExportPreferences.self, from: $0) }
            .flatMap { $0.isValid ? $0 : nil } ?? WorkspaceDataExportPreferences()
        self.appliesApplicationAppearance = appliesApplicationAppearance
        let storedApplicationLanguage = Self.value(
            ApplicationLanguage.self,
            forKey: Key.applicationLanguage,
            in: userDefaults,
            default: .system
        )
        applicationLanguage = storedApplicationLanguage
        storedApplicationLanguage.apply(to: userDefaults)
        startupBehavior = Self.value(
            ApplicationStartupBehavior.self,
            forKey: Key.startupBehavior,
            in: userDefaults,
            default: .restoreWorkspaces
        )
        appearance = Self.value(
            ApplicationAppearance.self,
            forKey: Key.appearance,
            in: userDefaults,
            default: .system
        )
        automaticallyChecksForUpdates =
            userDefaults.object(
                forKey: Key.automaticallyChecksForUpdates
            ) as? Bool ?? true
        editorColors = EditorColorSettings.load(userDefaults.data(forKey: Key.editorColors))
        editorANSIQuoteConnections = Set(userDefaults.stringArray(forKey: Key.editorANSIQuoteConnections) ?? [])
        editorThemes = userDefaults.data(forKey: Key.editorThemes)
            .flatMap { try? JSONDecoder().decode([SavedEditorTheme].self, from: $0) } ?? []
        editorFontFamily =
            userDefaults.string(
                forKey: Key.editorFontFamily
            ) ?? ""
        editorFontSize = Self.clamped(
            (
                userDefaults.object(forKey: Key.editorFontSize) as? Double
                    ?? Double(NSFont.systemFontSize)
            ).rounded(),
            to: 11...18
        )
        dataGridFontFamily =
            userDefaults.string(
                forKey: Key.dataGridFontFamily
            ) ?? ""
        dataGridFontSize = Self.clamped(
            (
                userDefaults.object(forKey: Key.dataGridFontSize) as? Double
                    ?? Double(NSFont.systemFontSize)
            ).rounded(),
            to: 11...18
        )
        editorIndentationStyle = Self.value(
            EditorIndentationStyle.self,
            forKey: Key.editorIndentationStyle,
            in: userDefaults,
            default: .spaces
        )
        let storedIndentationWidth =
            userDefaults.object(
                forKey: Key.editorIndentationWidth
            ) as? Int ?? 4
        editorIndentationWidth =
            Self.supportedIndentationWidths.contains(storedIndentationWidth)
            ? storedIndentationWidth
            : 4
        editorCompletionKey = Self.value(
            EditorCompletionKey.self,
            forKey: Key.editorCompletionKey,
            in: userDefaults,
            default: .returnOrTab
        )
        sqlKeywordCase = Self.value(
            SQLKeywordCase.self,
            forKey: Key.sqlKeywordCase,
            in: userDefaults,
            default: .uppercase
        )
        // Migrate the old implicit 60-second deadline once. Long DDL must be
        // allowed to finish; users can still deliberately choose a limit later.
        if !userDefaults.bool(forKey: Key.unlimitedQueryTimeoutMigrated) {
            userDefaults.set(QueryTimeoutOption.unlimited.rawValue, forKey: Key.queryTimeout)
            userDefaults.set(true, forKey: Key.unlimitedQueryTimeoutMigrated)
        }
        queryTimeout = Self.value(
            QueryTimeoutOption.self,
            forKey: Key.queryTimeout,
            in: userDefaults,
            default: .unlimited
        )
        queryResultRowLimit = Self.value(
            QueryResultRowLimit.self,
            forKey: Key.queryResultRowLimit,
            in: userDefaults,
            default: .rows1_000
        )
        confirmsDangerousSQL =
            userDefaults.object(
                forKey: Key.confirmsDangerousSQL
            ) as? Bool ?? true
        let storedPageSize =
            userDefaults.object(
                forKey: Key.tableDataPageSize
            ) as? Int
        tableDataPageSize =
            Self.supportedPageSizes.contains(storedPageSize ?? 0)
            ? storedPageSize ?? 200
            : 200
        usesAlternatingTableRows =
            userDefaults.object(
                forKey: Key.usesAlternatingTableRows
            ) as? Bool ?? true
        showsSQLColumnComments = userDefaults.object(forKey: Key.showsSQLColumnComments) as? Bool ?? true
        showsSQLInspectorColumnComments = userDefaults.object(forKey: Key.showsSQLInspectorColumnComments) as? Bool ?? true
        showsSQLColumnTypes = userDefaults.object(forKey: Key.showsSQLColumnTypes) as? Bool ?? true
        formatsTimestamps = userDefaults.object(forKey: Key.formatsTimestamps) as? Bool ?? true
        tableNullDisplayStyle = Self.value(
            TableNullDisplayStyle.self,
            forKey: Key.tableNullDisplayStyle,
            in: userDefaults,
            default: .uppercase
        )
        tableEmptyStringDisplayStyle = Self.value(
            TableEmptyStringDisplayStyle.self,
            forKey: Key.tableEmptyStringDisplayStyle,
            in: userDefaults,
            default: .uppercase
        )
        copyIncludesColumnNames =
            userDefaults.object(
                forKey: Key.copyIncludesColumnNames
            ) as? Bool ?? false
        automaticallyResolvesVisibleRedisKeyTypes =
            userDefaults.object(
                forKey: Key.automaticallyResolvesVisibleRedisKeyTypes
            ) as? Bool ?? true
        let storedRedisTypeBatchSize = userDefaults.object(
            forKey: Key.redisVisibleKeyTypeBatchSize
        ) as? Int
        redisVisibleKeyTypeBatchSize =
            Self.supportedRedisVisibleKeyTypeBatchSizes.contains(
                storedRedisTypeBatchSize ?? 0
            )
            ? storedRedisTypeBatchSize ?? 50
            : 50
    }

    public static func initialize() {
        _ = shared
    }

    public var interfaceLocale: Locale {
        ApplicationLanguage.activeInterfaceLanguage.locale
    }

    public var settingsWindowTitle: String {
        SettingsCopy(language: .activeInterfaceLanguage).settings
    }

    func editorFont() -> NSFont {
        Self.monospacedFont(
            family: editorFontFamily,
            size: CGFloat(editorFontSize)
        )
    }

    func dataGridFont() -> NSFont {
        Self.monospacedFont(
            family: dataGridFontFamily,
            size: CGFloat(dataGridFontSize)
        )
    }

    var queryExecutionOptions: QueryExecutionOptions {
        QueryExecutionOptions(
            statementTimeout: queryTimeout.duration,
            maximumResultRows: queryResultRowLimit.maximumRows
        )
    }

    private static func monospacedFont(
        family: String,
        size: CGFloat
    ) -> NSFont {
        guard !family.isEmpty else {
            return NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
        }
        return NSFontManager.shared.font(
            withFamily: family,
            traits: [],
            weight: 5,
            size: size
        ) ?? NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
    }

    func resetGeneral() {
        applicationLanguage = .system
        startupBehavior = .restoreWorkspaces
        automaticallyChecksForUpdates = true
    }

    func resetAppearance() {
        appearance = .system
        editorFontFamily = ""
        editorFontSize = Double(NSFont.systemFontSize)
        dataGridFontFamily = ""
        dataGridFontSize = Double(NSFont.systemFontSize)
    }

    func resetEditor() {
        editorColors = EditorColorSettings()
        editorIndentationStyle = .spaces
        editorIndentationWidth = 4
        editorCompletionKey = .returnOrTab
        sqlKeywordCase = .uppercase
    }

    func resetQuery() {
        queryTimeout = .unlimited
        queryResultRowLimit = .rows1_000
        confirmsDangerousSQL = true
    }

    func resetData() {
        dataExport = WorkspaceDataExportPreferences()
        tableDataPageSize = 200
        usesAlternatingTableRows = true
        showsSQLColumnComments = true
        showsSQLInspectorColumnComments = true
        showsSQLColumnTypes = true
        formatsTimestamps = true
        tableNullDisplayStyle = .uppercase
        tableEmptyStringDisplayStyle = .uppercase
        copyIncludesColumnNames = false
        automaticallyResolvesVisibleRedisKeyTypes = true
        redisVisibleKeyTypeBatchSize = 50
    }

    func applyApplicationAppearance() {
        guard appliesApplicationAppearance else { return }
        NSApplication.shared.appearance = appearance.appKitAppearance
    }

    private static let supportedPageSizes = [50, 100, 200, 500, 1_000]
    private static let supportedIndentationWidths = EditorPreferenceRules.indentationWidths
    static let supportedRedisVisibleKeyTypeBatchSizes = [
        10, 25, 50, 100, 200, 500,
    ]

    private static func value<T>(
        _ type: T.Type,
        forKey key: String,
        in defaults: UserDefaults,
        default defaultValue: T
    ) -> T where T: RawRepresentable, T.RawValue == String {
        guard let rawValue = defaults.string(forKey: key),
            let value = T(rawValue: rawValue)
        else {
            return defaultValue
        }
        return value
    }

    private static func clamped<T: Comparable>(
        _ value: T,
        to range: ClosedRange<T>
    ) -> T {
        min(max(value, range.lowerBound), range.upperBound)
    }

    static let cloudPreferences: [CloudPreference<ApplicationPreferences>] = [
        .raw("mac.preferences.v1.applicationLanguage", \.applicationLanguage),
        .raw("mac.preferences.v1.startupBehavior", \.startupBehavior),
        .raw("mac.preferences.v1.appearance", \.appearance),
        .value("mac.preferences.v1.automaticallyChecksForUpdates", \.automaticallyChecksForUpdates),
        .value("mac.preferences.v1.editorColors", \.editorColors),
        .value("mac.preferences.v1.editorThemes", \.editorThemes),
        .strings("mac.preferences.v1.editorANSIQuoteConnections", \.editorANSIQuoteConnections),
        .value("mac.preferences.v1.editorFontFamily", \.editorFontFamily),
        .value("mac.preferences.v1.editorFontSize", \.editorFontSize),
        .value("mac.preferences.v1.dataGridFontFamily", \.dataGridFontFamily),
        .value("mac.preferences.v1.dataGridFontSize", \.dataGridFontSize),
        .raw("mac.preferences.v1.editorIndentationStyle", \.editorIndentationStyle),
        .value("mac.preferences.v1.editorIndentationWidth", \.editorIndentationWidth),
        .raw("mac.preferences.v1.editorCompletionKey", \.editorCompletionKey),
        .raw("mac.preferences.v1.sqlKeywordCase", \.sqlKeywordCase),
        .raw("mac.preferences.v1.queryTimeout", \.queryTimeout),
        .raw("mac.preferences.v1.queryResultRowLimit", \.queryResultRowLimit),
        .value("mac.preferences.v1.confirmsDangerousSQL", \.confirmsDangerousSQL),
        .value("mac.preferences.v1.tableDataPageSize", \.tableDataPageSize),
        .value("mac.preferences.v1.usesAlternatingTableRows", \.usesAlternatingTableRows),
        .value("mac.preferences.v1.showsSQLColumnComments", \.showsSQLColumnComments),
        .value("mac.preferences.v1.showsSQLInspectorColumnComments", \.showsSQLInspectorColumnComments),
        .value("mac.preferences.v1.showsSQLColumnTypes", \.showsSQLColumnTypes),
        .value("mac.preferences.v1.formatsTimestamps", \.formatsTimestamps),
        .raw("mac.preferences.v1.tableNullDisplayStyle", \.tableNullDisplayStyle),
        .raw("mac.preferences.v1.tableEmptyStringDisplayStyle", \.tableEmptyStringDisplayStyle),
        .value("mac.preferences.v1.copyIncludesColumnNames", \.copyIncludesColumnNames),
        .value("mac.preferences.v1.automaticallyResolvesVisibleRedisKeyTypes", \.automaticallyResolvesVisibleRedisKeyTypes),
        .value("mac.preferences.v1.redisVisibleKeyTypeBatchSize", \.redisVisibleKeyTypeBatchSize),
        .value("mac.preferences.v1.dataExport", \.dataExport),
    ]

    private enum Key {
        static let dataExport = "preferences.data.export"
        static let applicationLanguage = "preferences.general.applicationLanguage"
        static let startupBehavior = "preferences.general.startupBehavior"
        static let appearance = "preferences.general.appearance"
        static let automaticallyChecksForUpdates =
            "preferences.general.automaticallyChecksForUpdates"
        static let editorColors = EditorPreferenceKey.colors
        static let editorThemes = EditorPreferenceKey.themes
        static let editorANSIQuoteConnections = EditorPreferenceKey.ansiQuoteConnections
        static let editorFontFamily = EditorPreferenceKey.fontFamily
        static let editorFontSize = EditorPreferenceKey.fontSize
        static let dataGridFontFamily =
            "preferences.appearance.dataGridFontFamily"
        static let dataGridFontSize =
            "preferences.appearance.dataGridFontSize"
        static let editorIndentationStyle =
            EditorPreferenceKey.indentationStyle
        static let editorIndentationWidth =
            EditorPreferenceKey.indentationWidth
        static let editorCompletionKey = EditorPreferenceKey.completionKey
        static let sqlKeywordCase = EditorPreferenceKey.keywordCase
        static let queryTimeout = "preferences.query.timeout"
        static let unlimitedQueryTimeoutMigrated = "preferences.query.unlimitedTimeoutMigrated"
        static let queryResultRowLimit = "preferences.query.resultRowLimit"
        static let confirmsDangerousSQL =
            "preferences.query.confirmsDangerousSQL"
        static let tableDataPageSize = "preferences.data.pageSize"
        static let usesAlternatingTableRows =
            "preferences.data.usesAlternatingRows"
        static let tableNullDisplayStyle =
            "preferences.data.nullDisplayStyle"
        static let showsSQLColumnComments = "preferences.data.showsSQLColumnComments"
        static let showsSQLInspectorColumnComments = "preferences.data.showsSQLInspectorColumnComments"
        static let showsSQLColumnTypes = "preferences.data.showsSQLColumnTypes"
        static let formatsTimestamps = "preferences.data.formatsTimestamps"
        static let tableEmptyStringDisplayStyle =
            "preferences.data.emptyStringDisplayStyle"
        static let copyIncludesColumnNames =
            "preferences.data.copyIncludesColumnNames"
        static let automaticallyResolvesVisibleRedisKeyTypes =
            "preferences.data.redisAutomaticallyResolvesVisibleKeyTypes"
        static let redisVisibleKeyTypeBatchSize =
            "preferences.data.redisVisibleKeyTypeBatchSize"
    }
}
