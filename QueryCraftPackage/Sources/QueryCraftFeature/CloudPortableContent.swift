#if os(iOS)
import QueryCraftMobileCore
#endif
import CryptoKit
import Foundation
import Observation

func cloudStableID(_ text: String) -> UUID {
    let b = Array(SHA256.hash(data: Data(text.utf8)).prefix(16))
    return UUID(uuid: (b[0],b[1],b[2],b[3],b[4],b[5],b[6],b[7],b[8],b[9],b[10],b[11],b[12],b[13],b[14],b[15]))
}

struct CloudDraft: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let origin: UUID
    let documentID: UUID
    let connectionID: UUID
    var database: String?
    var sql: String
    var updatedAt: Date
    var fingerprint: UUID { cloudStableID(connectionID.uuidString + "\0" + (database ?? "") + "\0" + sql) }
}
struct CloudHistoryChunk: Codable, Equatable, Identifiable, Sendable {
    let eventID: UUID
    let connectionID: UUID
    let index: Int
    let count: Int
    let bytes: Data
    let updatedAt: Date
    var id: UUID { cloudStableID(eventID.uuidString + "." + String(index)) }
}
struct CloudHistoryEntry: Identifiable, Sendable {
    let id: UUID
    let connectionID: UUID
    let text: String
    let updatedAt: Date
}

/// A portable inbox. Importing a draft never touches an open editor; opening it
/// creates a new local document, so two devices' edits remain separate copies.
@MainActor @Observable
final class CloudPortableContent {
    static let shared = CloudPortableContent()
    private struct Archive: Codable {
        var drafts: [CloudDraft] = []
        var chunks: [CloudHistoryChunk] = []
        var dismissed: [UUID: UUID] = [:]
    }
    @ObservationIgnored let url: URL
    private var archive = Archive()
    private(set) var error: String?
    init(url: URL = QueryCraftStorageLocation.applicationSupportDirectory.appending(path: "PortableContent.json")) {
        self.url = url
        do {
            if FileManager.default.fileExists(atPath: url.path) {
                let data = try Data(contentsOf: url)
                guard data.count <= 32 * 1024 * 1024 else { throw CocoaError(.fileReadCorruptFile) }
                let loaded = try JSONDecoder().decode(Archive.self, from: data)
                guard Set(loaded.drafts.map(\.id)).count == loaded.drafts.count,
                      Set(loaded.chunks.map(\.id)).count == loaded.chunks.count,
                      loaded.drafts.allSatisfy({ $0.id == cloudStableID($0.origin.uuidString + "." + $0.documentID.uuidString)
                          && $0.sql.utf8.count <= 262_144 && $0.updatedAt.timeIntervalSince1970.isFinite }),
                      loaded.chunks.allSatisfy({ (1...6).contains($0.count) && (0..<$0.count).contains($0.index)
                          && $0.bytes.count <= 192 * 1024 && $0.updatedAt.timeIntervalSince1970.isFinite })
                else { throw CocoaError(.fileReadCorruptFile) }
                archive = loaded
            }
        } catch { self.error = error.localizedDescription }
    }
    var drafts: [CloudDraft] { archive.drafts.sorted { $0.updatedAt > $1.updatedAt } }
    var history: [CloudHistoryEntry] {
        Dictionary(grouping: archive.chunks, by: \.eventID).compactMap { id, parts in
            let parts = parts.sorted { $0.index < $1.index }
            guard let first = parts.first, parts.count == first.count,
                  parts.enumerated().allSatisfy({ $0.offset == $0.element.index && $0.element.count == first.count && $0.element.connectionID == first.connectionID }) else { return nil }
            let data = parts.reduce(into: Data()) { $0.append($1.bytes) }
            guard data.count <= 1_048_576, let text = String(data: data, encoding: .utf8),
                  cloudStableID(first.connectionID.uuidString + "\0" + text) == id else { return nil }
            return CloudHistoryEntry(id: id, connectionID: first.connectionID, text: text, updatedAt: first.updatedAt)
        }.sorted { $0.updatedAt == $1.updatedAt ? $0.id.uuidString < $1.id.uuidString : $0.updatedAt > $1.updatedAt }
    }
    private func update(local: Bool, _ change: (inout Archive) throws -> Void) throws {
        guard error == nil else { throw CocoaError(.fileReadCorruptFile) }
        var next = archive; try change(&next)
        let data = try JSONEncoder().encode(next)
        guard data.count <= 32 * 1024 * 1024 else { throw CocoaError(.fileWriteUnknown) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        archive = next
        if local { NotificationCenter.default.post(name: .cloudPortableDataChanged, object: nil) }
    }
    func collectDrafts(_ values: [RecoverableDraft], origin: UUID) throws {
        guard error == nil else { throw CocoaError(.fileReadCorruptFile) }
        let ids = Set(values.filter { !$0.sql.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.map { cloudStableID(origin.uuidString + "." + $0.id.uuidString) })
        var incoming: [CloudDraft] = []
        for value in values where !value.sql.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard value.sql.utf8.count <= 262_144 else { continue }
            let draft = CloudDraft(id: cloudStableID(origin.uuidString + "." + value.id.uuidString), origin: origin,
                documentID: value.id, connectionID: value.connectionProfileID, database: value.defaultDatabase, sql: value.sql, updatedAt: value.updatedAt)
            if archive.dismissed[draft.id] == draft.fingerprint { continue }
            if let existing = archive.drafts.first(where: { $0.id == draft.id }), existing.fingerprint == draft.fingerprint { incoming.append(existing) }
            else { incoming.append(draft) }
        }
        let next = archive.drafts.filter { $0.origin != origin && !ids.contains($0.id) } + incoming
        guard next != archive.drafts else { return }
        try update(local: true) { $0.drafts = next }
    }
    func removeDraft(_ id: UUID, local: Bool = true) throws {
        try update(local: local) { state in
            if let draft = state.drafts.first(where: { $0.id == id }) { state.dismissed[id] = draft.fingerprint }
            state.drafts.removeAll { $0.id == id }
        }
    }
    func recordHistory(_ text: String, connectionID: UUID, date: Date = .now) throws {
        let data = Data(text.utf8)
        guard !data.isEmpty, data.count <= 1_048_576 else { return }
        let event = cloudStableID(connectionID.uuidString + "\0" + text), size = 192 * 1024
        if let previous = archive.chunks.first(where: { $0.eventID == event }), previous.updatedAt > date { return }
        let count = (data.count + size - 1) / size
        let parts = (0..<count).map { index in CloudHistoryChunk(eventID: event, connectionID: connectionID, index: index, count: count,
            bytes: data.subdata(in: index * size ..< min((index + 1) * size, data.count)), updatedAt: date) }
        try update(local: true) { state in state.chunks.removeAll { $0.eventID == event }; state.chunks += parts }
        try trimHistory(local: true)
    }
    func removeHistory(_ id: UUID) throws { try update(local: true) { $0.chunks.removeAll { $0.eventID == id } } }
    private func trimHistory(local: Bool) throws {
        var remove = Set<UUID>()
        for entries in Dictionary(grouping: history, by: \.connectionID).values {
            var bytes = 0
            for (index, item) in entries.enumerated() {
                bytes += item.text.utf8.count
                if index >= 50 || bytes > 1_048_576 { remove.insert(item.id) }
            }
        }
        if !remove.isEmpty { try update(local: local) { $0.chunks.removeAll { remove.contains($0.eventID) } } }
    }
    func adapters() -> [CloudLibraryAdapter] {
        [.init(kind: .draft, read: { [self] in
            guard error == nil else { throw CocoaError(.fileReadCorruptFile) }
            return try Dictionary(uniqueKeysWithValues: drafts.map { ($0.id, try CloudLibraryItem.encode($0, modifiedAt: $0.updatedAt)) })
        }, apply: { [self] id, data in
            if let data {
                let draft = try JSONDecoder().decode(CloudDraft.self, from: data)
                guard draft.id == id, id == cloudStableID(draft.origin.uuidString + "." + draft.documentID.uuidString), draft.sql.utf8.count <= 262_144,
                      draft.updatedAt.timeIntervalSince1970.isFinite else { throw CocoaError(.fileReadCorruptFile) }
                try update(local: false) { $0.drafts.removeAll { $0.id == id }; $0.drafts.append(draft); $0.dismissed[id] = nil }
            } else { try removeDraft(id, local: false) }
            return true
        }), .init(kind: .esHistory, read: { [self] in
            guard error == nil else { throw CocoaError(.fileReadCorruptFile) }
            return try Dictionary(uniqueKeysWithValues: archive.chunks.map { ($0.id, try CloudLibraryItem.encode($0, modifiedAt: $0.updatedAt)) })
        }, apply: { [self] id, data in
            if let data {
                let chunk = try JSONDecoder().decode(CloudHistoryChunk.self, from: data)
                guard chunk.id == id, (1...6).contains(chunk.count), (0..<chunk.count).contains(chunk.index),
                      chunk.bytes.count <= 192 * 1024, chunk.updatedAt.timeIntervalSince1970.isFinite else { throw CocoaError(.fileReadCorruptFile) }
                try update(local: false) { $0.chunks.removeAll { $0.id == id }; $0.chunks.append(chunk) }
                try trimHistory(local: false)
            } else { try update(local: false) { $0.chunks.removeAll { $0.id == id } } }
            return true
        })]
    }
}
