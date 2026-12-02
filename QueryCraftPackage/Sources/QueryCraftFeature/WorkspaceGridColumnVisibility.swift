import SwiftUI
#if os(iOS)
import QueryCraftMobileCore
#endif

enum WorkspaceGridColumnScope: Hashable {
    case table([String])
    case result([String], [WorkspaceDatabaseDataColumn])
}

@MainActor @Observable
final class WorkspaceGridColumnPreferences {
    static let tables = WorkspaceGridColumnPreferences()
    private let defaults: UserDefaults
    private var selections: [WorkspaceGridColumnScope: Set<String>] = [:]

    @ObservationIgnored private var resultSlots: [Int: WorkspaceGridColumnScope] = [:]

    func displayResult(_ scope: WorkspaceGridColumnScope, at slot: Int) {
        guard case .result = scope, resultSlots[slot] != scope else { return }
        if let previous = resultSlots[slot] { selections.removeValue(forKey: previous) }
        resultSlots[slot] = scope
    }

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    private func storageKey(_ scope: WorkspaceGridColumnScope) -> String? {
        guard case let .table(parts) = scope else { return nil }
        let identifier = parts.map { "\($0.utf8.count):\($0)" }.joined()
        // CFPreferences truncates keys containing the NUL separators in mobile object IDs.
        if identifier.utf8.contains(0) {
            return "grid.hiddenColumns.encoded." + Data(identifier.utf8).base64EncodedString()
        }
        return "grid.hiddenColumns." + identifier
    }

    func selection(for scope: WorkspaceGridColumnScope) -> Set<String> {
        if let selection = selections[scope] { return selection }
        guard let key = storageKey(scope) else { return [] }
        return Set(defaults.stringArray(forKey: key) ?? [])
    }

    func set(_ selection: Set<String>, for scope: WorkspaceGridColumnScope) {
        selections[scope] = selection.isEmpty ? nil : selection
        if let key = storageKey(scope) {
            if selection.isEmpty { defaults.removeObject(forKey: key) }
            else { defaults.set(selection.sorted(), forKey: key) }
        }
    }
}

struct WorkspaceGridColumnVisibility: Equatable {
    let scope: WorkspaceGridColumnScope
    let names: [String]
    let hidden: IndexSet
    private let keys: [String]
    private let preferences: WorkspaceGridColumnPreferences

    @MainActor init(scope: WorkspaceGridColumnScope, names: [String], preferences: WorkspaceGridColumnPreferences) {
        self.scope = scope
        self.names = names
        self.preferences = preferences
        var counts: [String: Int] = [:]
        let keys = names.map { name in
            let occurrence = counts[name, default: 0]
            counts[name] = occurrence + 1
            return "\(occurrence):\(name)"
        }
        self.keys = keys
        let saved = preferences.selection(for: scope)
        var indexes = IndexSet(keys.indices.filter { saved.contains(keys[$0]) })
        if !names.isEmpty, indexes.count == names.count { indexes.remove(0) }
        hidden = indexes
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.scope == rhs.scope && lhs.names == rhs.names && lhs.hidden == rhs.hidden && lhs.preferences === rhs.preferences
    }

    func label(_ index: Int) -> String {
        let name = names[index]
        guard names.firstIndex(of: name) != names.lastIndex(of: name) else { return name }
        return "\(name) (#\(index + 1))"
    }

    @MainActor func hide(_ index: Int) {
        let latest = current
        guard names.indices.contains(index), latest.hidden.count + 1 < names.count else { return }
        var saved = preferences.selection(for: scope)
        saved.subtract(keys)
        saved.formUnion(latest.hidden.map { keys[$0] })
        saved.insert(keys[index])
        preferences.set(saved, for: scope)
    }

    @MainActor func restore(_ index: Int) {
        guard hidden.contains(index) else { return }
        preferences.set(preferences.selection(for: scope).subtracting([keys[index]]), for: scope)
    }

    @MainActor func restoreAll() { preferences.set([], for: scope) }

    @MainActor var current: Self { Self(scope: scope, names: names, preferences: preferences) }
}

struct WorkspaceGridRestoreMenu: View {
    let visibility: WorkspaceGridColumnVisibility

    var body: some View {
        if !visibility.hidden.isEmpty {
            Menu {
                ForEach(Array(visibility.hidden), id: \.self) { index in
                    Button(visibility.label(index)) { visibility.restore(index) }
                }
                Divider()
                Button(AppCopy.current.text("全部恢复", "Show All Columns")) { visibility.restoreAll() }
            } label: {
                Label(AppCopy.current.text("已隐藏 \(visibility.hidden.count) 列", "Hidden Columns (\(visibility.hidden.count))"),
                      systemImage: "rectangle.split.3x1")
            }
            .fixedSize()
            .accessibilityIdentifier("restoreHiddenGridColumns")
        }
    }
}
