import Foundation

/// Typed allowlist. Applying a remote setting uses its normal setter, including
/// validation and live appearance/editor updates; arbitrary defaults never sync.
@MainActor
struct CloudPreference<Root: AnyObject> {
    let name: String
    let read: (Root) throws -> Data
    let apply: (Root, Data) throws -> Void

    static func value<T: Codable>(_ name: String, _ path: ReferenceWritableKeyPath<Root, T>) -> Self {
        .init(name: name, read: { try encode($0[keyPath: path]) }, apply: {
            $0[keyPath: path] = try JSONDecoder().decode(T.self, from: $1)
        })
    }
    static func raw<T: RawRepresentable>(_ name: String, _ path: ReferenceWritableKeyPath<Root, T>) -> Self
    where T.RawValue == String {
        .init(name: name, read: { try encode($0[keyPath: path].rawValue) }, apply: { root, data in
            let raw = try JSONDecoder().decode(String.self, from: data)
            guard let value = T(rawValue: raw) else { throw CloudSyncRecordCodingError.missingField(name) }
            root[keyPath: path] = value
        })
    }
    static func strings(_ name: String, _ path: ReferenceWritableKeyPath<Root, Set<String>>) -> Self {
        .init(name: name, read: { try encode($0[keyPath: path].sorted()) }, apply: {
            $0[keyPath: path] = Set(try JSONDecoder().decode([String].self, from: $1))
        })
    }
    private static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(value)
    }
}
