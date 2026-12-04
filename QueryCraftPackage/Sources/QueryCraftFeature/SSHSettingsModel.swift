import Foundation
import Observation

@MainActor @Observable
final class SSHSettingsModel {
    var profiles: [SSHConnection] = []
    var policy = MCPPolicy()
    var loaded = false
    var busy = false
    var error: String?
    var status = ""
    var search = ""
    private var reloadPending = false
    let service: SSHConnectionService
    init(service: SSHConnectionService = SSHConnectionService()) { self.service = service }
    var filtered: [SSHConnection] {
        profiles.filter { search.isEmpty || "\($0.name) \($0.host) \($0.username)".localizedCaseInsensitiveContains(search) }
    }
    func load() async {
        guard !busy else { reloadPending = true; return }; busy = true
        defer {
            busy = false
            if reloadPending { reloadPending = false; Task { await self.load() } }
        }
        do {
            let snapshot = try await service.snapshot()
            try Task.checkCancellation()
            profiles = snapshot.profiles; policy = snapshot.policy; loaded = true; error = nil
        } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
    func remove(_ profile: SSHConnection) async {
        guard !busy else { return }; busy = true
        do { try await service.remove(profile); error = nil; status = AppCopy.current.text("已删除连接及保存的凭据。", "Connection and saved credential removed.") }
        catch {
            let message = error.localizedDescription
            busy = false; await load(); self.error = message; return
        }
        busy = false; await load()
    }
}

@MainActor @Observable
final class SSHConnectionDraft: Identifiable {
    typealias Authentication = SSHAuthentication
    let id: UUID
    let original: SSHConnection?
    let copySource: SSHConnection?
    var name: String
    var groupID: UUID?
    var host: String
    var port: String
    var username: String
    var fingerprint: String
    var authentication: Authentication
    var keyPath: String
    var agentSocketPath: String
    var jumpConnectionID: UUID?
    var keyHasPassphrase: Bool
    var reuseCopiedCredential = true
    var secret = ""
    var verifiedHost: Bool
    var access: SSHAccess
    var fileRead: Bool
    var fileTransfer: Bool
    var fileManagement: Bool
    var expectedAccess: SSHAccountAccess?
    var busy = false
    var feedback = ""
    var error: String?
    convenience init(profile: SSHConnection? = nil, policy: MCPPolicy = MCPPolicy()) {
        self.init(original: profile, copySource: nil, policy: policy)
    }
    convenience init(duplicating profile: SSHConnection, policy: MCPPolicy) {
        self.init(original: nil, copySource: profile, policy: policy)
    }
    private init(original: SSHConnection?, copySource: SSHConnection?, policy: MCPPolicy) {
        self.original = original; self.copySource = copySource
        let profile = original ?? copySource
        let savedAccess = original.map { SSHAccountAccess(id: $0.id, policy: policy) }
        expectedAccess = savedAccess
        id = original?.id ?? UUID(); groupID = profile?.groupID
        name = copySource.map {
            let title = AppCopy.current.text("\($0.name) 副本", "\($0.name) Copy")
            return title.utf8.count <= 256 ? title : AppCopy.current.text("SSH 副本", "SSH Copy")
        } ?? original?.name ?? ""
        host = profile?.host ?? ""; port = String(profile?.port ?? 22)
        username = profile?.username ?? "root"; fingerprint = profile?.hostFingerprint ?? ""
        authentication = profile?.authenticationMethod ?? .password
        agentSocketPath = profile?.agentSocketPath ?? ""; jumpConnectionID = profile?.jumpConnectionID
        keyPath = profile?.privateKeyPath ?? ""; keyHasPassphrase = profile?.storesCredential ?? false
        verifiedHost = profile != nil; access = savedAccess?.access ?? .denied
        fileManagement = savedAccess?.fileManagement ?? false
        fileRead = savedAccess?.fileRead ?? false
        fileTransfer = savedAccess?.fileTransfer ?? false
    }
    func synchronizeAccess(service: SSHConnectionService) async {
        guard let expectedAccess, !busy else { return }
        guard access == expectedAccess.access, fileRead == expectedAccess.fileRead, fileTransfer == expectedAccess.fileTransfer, fileManagement == expectedAccess.fileManagement else { return }
        guard let snapshot = try? await service.snapshot() else { return }
        guard !busy, access == expectedAccess.access, fileRead == expectedAccess.fileRead, fileTransfer == expectedAccess.fileTransfer, fileManagement == expectedAccess.fileManagement else { return }
        let value = SSHAccountAccess(id: id, policy: snapshot.policy)
        fileManagement = value.fileManagement
        self.expectedAccess = value; access = value.access; fileRead = value.fileRead; fileTransfer = value.fileTransfer
    }
    var retainsCredential: Bool {
        original?.storesCredential == true && original?.authenticationMethod == authentication && (authentication == .password || original?.privateKeyPath == keyPath)
    }
    var canReuseCopiedCredential: Bool {
        guard let copySource, copySource.storesCredential, copySource.authenticationMethod == authentication else { return false }
        return authentication == .password || copySource.privateKeyPath == keyPath
    }
    private var credentialSource: SSHConnection? {
        reuseCopiedCredential && canReuseCopiedCredential ? copySource : nil
    }
    func profile() throws -> SSHConnection {
        guard verifiedHost else { throw MCPFailure(AppCopy.current.text("请先核对并确认服务器指纹。", "Verify and confirm the host fingerprint first.")) }
        let profile = SSHConnection(id: id, name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            host: host.trimmingCharacters(in: .whitespacesAndNewlines), port: Int(port) ?? 0,
            username: username.trimmingCharacters(in: .whitespacesAndNewlines),
            hostFingerprint: fingerprint.trimmingCharacters(in: .whitespacesAndNewlines),
            privateKeyPath: authentication == .privateKey ? keyPath : nil,
            storesCredential: authentication == .password || (authentication == .privateKey && keyHasPassphrase), authentication: authentication,
            agentSocketPath: authentication == .agent && !agentSocketPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? agentSocketPath.trimmingCharacters(in: .whitespacesAndNewlines) : nil,
            jumpConnectionID: jumpConnectionID, groupID: groupID, sortIndex: original?.sortIndex)
        try profile.validate()
        guard !profile.storesCredential || !secret.isEmpty || retainsCredential || credentialSource != nil else {
            throw MCPFailure(AppCopy.current.text("请输入密码或私钥口令。", "Enter a password or key passphrase."))
        }
        return profile
    }
    func readFingerprint(service: SSHConnectionService) async {
        guard !busy else { return }; busy = true; error = nil; feedback = ""
        defer { busy = false }
        do { fingerprint = try await service.fingerprint(host: host, port: Int(port) ?? 0, jumpConnectionID: jumpConnectionID); verifiedHost = false }
        catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
    func test(service: SSHConnectionService) async {
        guard !busy else { return }; busy = true; error = nil; feedback = ""
        defer { busy = false }
        do {
            let profile = try profile()
            try await service.test(profile, secret: profile.storesCredential && !secret.isEmpty ? secret : nil,
                                   copyingCredentialFrom: profile.storesCredential ? credentialSource : nil)
            feedback = AppCopy.current.text("连接成功，服务器指纹及账号认证通过。", "Connected. Host fingerprint and account authentication verified.")
        } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
    func save(service: SSHConnectionService) async -> Bool {
        guard !busy else { return false }; busy = true; error = nil; feedback = ""
        defer { busy = false }
        do {
            let profile = try profile()
            try await service.save(profile, original: original, secret: profile.storesCredential && !secret.isEmpty ? secret : nil,
                access: original == nil ? nil : access, fileRead: fileRead, fileTransfer: fileTransfer, fileManagement: fileManagement,
                expectingAccess: expectedAccess, copyingCredentialFrom: profile.storesCredential ? credentialSource : nil)
            secret = ""; return true
        } catch { self.error = error.localizedDescription; return false }
    }
}
