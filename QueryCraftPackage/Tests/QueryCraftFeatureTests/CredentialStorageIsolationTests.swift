import Foundation
import Testing
@testable import QueryCraftFeature

struct CredentialStorageIsolationTests {
    @Test func onlyOriginalDataDirectoryUsesLegacyProductionCredentials() {
        let production = URL.applicationSupportDirectory.appending(path: "QueryCraft")
        let development = URL.applicationSupportDirectory.appending(path: "QueryCraftDev")
        let fixture = URL.temporaryDirectory.appending(path: UUID().uuidString).appending(path: "QueryCraft")
        #expect(CredentialStorageIsolation.usesProductionLegacy(in: production))
        #expect(CredentialStorageIsolation.usesProductionLegacy(in: URL(fileURLWithPath: production.path, isDirectory: true)))
        #expect(!CredentialStorageIsolation.usesProductionLegacy(in: development))
        #expect(!CredentialStorageIsolation.usesProductionLegacy(in: fixture))
        #expect(CredentialStorageIsolation.legacyService(in: production) == "io.github.future0923.QueryCraft.connection-profile")
        let services = Set([production, development, fixture].map { CredentialStorageIsolation.legacyService(in: $0) })
        #expect(services.count == 3)
    }

    @Test func developmentDeletionOnlyTombstonesItsOwnVault() async throws {
        let production = URL.applicationSupportDirectory.appending(path: "QueryCraft")
        let development = URL.applicationSupportDirectory.appending(path: "QueryCraftDev")
        let account = UUID()
        let dev = SharedKeychainCredentialStore(directory: development)
        let request = try await dev.deletionRequest(for: account)
        #expect(request.operation == "save", "clear also deletes the unscoped legacy production item")
        #expect(request.account == account)
        #expect(request.vault == SharedKeychainCredentialStore.vaultIdentifier(in: development))
        #expect(request.vault != SharedKeychainCredentialStore.vaultIdentifier(in: production))
        let payload = try #require(request.password)
        #expect(try JSONDecoder().decode(SharedKeychainCredentialStore.Record.self, from: Data(payload.utf8)).password == nil)
        let original = try await SharedKeychainCredentialStore(directory: production).deletionRequest(for: account)
        #expect(original.operation == "clear", "preserve production legacy migration and deletion semantics")
    }
}
