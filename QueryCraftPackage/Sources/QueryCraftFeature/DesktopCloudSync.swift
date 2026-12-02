import AppKit
import Foundation
import GRDB

extension Notification.Name {
    /// Posted after connections, groups or saved queries changed because of
    /// iCloud sync, so open lists reload from storage.
    static let cloudSyncDidApplyRemoteChanges = Notification.Name("QueryCraftCloudSyncDidApplyRemoteChanges")
}

/// macOS entry point for iCloud sync.
@MainActor
public enum DesktopCloudSync {
    static let controller: CloudSyncController = makeController()

    private static func makeController() -> CloudSyncController {
        let database = SQLiteApplicationDatabase.shared
        return CloudSyncController(
            containerIdentifier: CloudSyncController.bundleContainerIdentifier(),
            defaults: .standard,
            makeMetadata: {
                let metadata = try await database.cloudSyncMetadataStore()
                try metadata.preparePortableLibraries()
                return metadata
            },
            makeLocal: { metadata in
                let credentials = KeychainCredentialStore(
                    directory: QueryCraftStorageLocation.applicationSupportDirectory,
                    allowsInteraction: true
                )
                return DesktopCloudSyncStore(
                    database: database,
                    metadata: metadata,
                    credentials: credentials,
                    snippets: { SQLSnippetStore.shared },
                    configurations: configurationStore(metadata),
                    ssh: SSHCloudSyncStore(directory: QueryCraftStorageLocation.applicationSupportDirectory,
                                           metadata: metadata, credentials: credentials),
                    library: CloudLibrarySync(metadata: metadata, options: .shared,
                        adapters: [ShellScriptStore(directory: QueryCraftStorageLocation.applicationSupportDirectory).cloudAdapter()]
                            + DataTransferLibraryStore.shared.cloudAdapters() + CloudPortableContent.shared.adapters())
                )
            },
            hasAccess: { await CloudSyncBilling.shared.checkAccess() }
        )
    }

    private static var configurationSync: DesktopCloudConfigurationSync?
    private static var policyObserver: NSObjectProtocol?

    private static func configurationStore(_ metadata: CloudSyncMetadataStore) -> DesktopCloudConfigurationSync {
        if let configurationSync { return configurationSync }
        let store = DesktopCloudConfigurationSync(metadata: metadata, preferences: .shared, policyStore: .init())
        configurationSync = store
        ApplicationPreferences.shared.onCloudConfigurationChange = {
            // A failed capture is retried and surfaced by prepareLocalChanges.
            try? store.capturePreferences()
            controller.localDataChanged()
        }
        policyObserver = NotificationCenter.default.addObserver(forName: MCPPolicyStore.didChange, object: nil, queue: .main) { note in
            guard note.object as? String == QueryCraftStorageLocation.applicationSupportDirectory.path else { return }
            Task { @MainActor in
                try? configurationSync?.prepare()
                controller.localDataChanged()
            }
        }
        return store
    }

    private static var outboxObservation: AnyDatabaseCancellable?
    private static var activationObserver: NSObjectProtocol?
    private static var sshObserver: NSObjectProtocol?
    private static var defaultsObserver: NSObjectProtocol?
    private static var portableObserver: NSObjectProtocol?
    private static var draftObservation: AnyDatabaseCancellable?

    public static func start() {
        guard controller.isAvailableInBuild, outboxObservation == nil else { return }
        defaultsObserver = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in
                guard let store = configurationSync, store.options.enabled(CloudSyncScope.preferences) else { return }
                if (try? store.views.capture(into: store.metadata)) == true { controller.localDataChanged() }
            }
        }
        CloudSyncOptions.shared.onScopeChange = { Task { await controller.scopeDidChange() } }
        portableObserver = NotificationCenter.default.addObserver(forName: .cloudPortableDataChanged, object: nil, queue: .main) { _ in
            Task { @MainActor in controller.localDataChanged() }
        }
        controller.onRemoteChangesApplied = {
            NotificationCenter.default.post(name: .cloudSyncDidApplyRemoteChanges, object: nil)
        }
        sshObserver = NotificationCenter.default.addObserver(forName: SSHConnectionService.settingsChanged, object: nil, queue: .main) { note in
            guard note.object as? String == QueryCraftStorageLocation.applicationSupportDirectory.path else { return }
            Task { @MainActor in controller.localDataChanged() }
        }
        SQLSnippetStore.shared.onLocalChange = { changed, deleted in
            controller.recordLocalChanges(changed.map { .init(entity: .snippet, id: $0) }, deleted: false)
            controller.recordLocalChanges(deleted.map { .init(entity: .snippet, id: $0) }, deleted: true)
        }
        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { controller.applicationBecameActive() }
        }
        Task {
            if let metadata = try? await SQLiteApplicationDatabase.shared.cloudSyncMetadataStore() {
                try? configurationStore(metadata).prepare()
                draftObservation = DatabaseRegionObservation(tracking: Table("recoverableDraft"))
                    .start(in: metadata.writer, onError: { _ in }, onChange: { _ in
                        Task { @MainActor in if CloudSyncOptions.shared.syncDrafts { controller.localDataChanged() } }
                    })
                // Writes from this process; MCP edits are picked up on the
                // next activation or periodic sync.
                outboxObservation = DatabaseRegionObservation(tracking: Table("cloudSyncOutbox"))
                    .start(in: metadata.writer, onError: { _ in }, onChange: { _ in
                        Task { @MainActor in controller.localDataChanged() }
                    })
            }
            await controller.startIfEnabled()
        }
    }
}
