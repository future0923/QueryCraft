import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Both platforms expose the same opt-in scopes and recoverable content.
struct CloudPortableSettingsSection: View {
    @Bindable private var options: CloudSyncOptions
    private let content: CloudPortableContent
    #if os(macOS)
    @State private var showsInbox = false
    @State private var showsScopes = false
    #endif
    init(options: CloudSyncOptions = .shared, content: CloudPortableContent = .shared) {
        self.options = options; self.content = content
    }
    var body: some View {
        Section {
            #if os(iOS)
            NavigationLink {
                CloudSyncScopeView(options: options)
            } label: {
                LabeledContent("同步内容", value: "已选 \(options.selectedCount) / \(CloudSyncScope.available.count) 项")
            }
            .accessibilityIdentifier("sync.scopes")
            NavigationLink("查看草稿与历史") { CloudPortableInboxView(content: content) }
            #else
            Button { showsScopes = true } label: {
                HStack {
                    Text("同步内容")
                    Spacer()
                    Text("已选 \(options.selectedCount) / \(CloudSyncScope.available.count) 项").foregroundStyle(.secondary)
                    Image(systemName: "chevron.right").foregroundStyle(.secondary)
                }
            }.buttonStyle(.borderless).accessibilityIdentifier("sync.scopes")
            Button { showsInbox = true } label: {
                Text("查看草稿与历史").fixedSize(horizontal: false, vertical: true)
            }.buttonStyle(.borderless)
            #endif
        } footer: {
            Text("按类别选择当前设备要同步的内容，关闭后保留已有数据。")
        }
        #if os(macOS)
        .sheet(isPresented: $showsScopes) { CloudSyncScopeView(options: options) }
        .sheet(isPresented: $showsInbox) { CloudPortableInboxView(content: content) }
        #endif
    }
}

/// macOS opens these views in independent sheets. On iOS both destinations
/// share the settings navigation stack, even when Form recycles its rows.
private struct CloudPortableNavigation<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        #if os(macOS)
        NavigationStack { content() }
        #else
        content()
        #endif
    }
}

struct CloudSyncScopeView: View {
    @Bindable var options: CloudSyncOptions
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        CloudPortableNavigation {
            Form {
                Section("连接与内容") {
                    rows([.connections, .ssh, .snippets, .shell, .transfer])
                }
                Section("设置") { rows([.preferences, .mcp]) }
                Section {
                    rows([.drafts, .history])
                } header: { Text("草稿与历史") } footer: {
                    Text("草稿和请求历史可能包含业务数据，默认关闭。草稿按设备保留副本，每份最多 256 KiB；同步内容不会自动执行。")
                }
                Section {
                    Text("选择仅作用于当前设备，修改后自动生效。关闭后保留本地与云端已有内容，重新开启后继续同步。")
                        .foregroundStyle(.secondary)
                    Text("传输任务和草稿保留原连接引用，使用时需要对应连接。")
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            #if os(macOS)
            .scrollContentBackground(.hidden)
            .background(Color(nsColor: .queryCraftCanvas))
            #endif
            .navigationTitle("同步内容")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
        #if os(macOS)
        .frame(minWidth: 480, idealWidth: 520, minHeight: 480, idealHeight: 620)
        .background(Color(nsColor: .queryCraftCanvas))
        #endif
    }
    @ViewBuilder private func rows(_ scopes: [CloudSyncScope]) -> some View {
        ForEach(scopes.filter(\.available)) { scope in
            Toggle(isOn: Binding(get: { options.enabled(scope) }, set: { options.setEnabled($0, for: scope) })) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(scope.title)
                    Text(scope.detail).font(.caption).foregroundStyle(.secondary)
                }
            }
            .accessibilityIdentifier("sync.scope." + scope.rawValue)
            #if os(iOS)
            .tint(.green)
            #endif
        }
    }
}

struct CloudPortableInboxView: View {
    private let content: CloudPortableContent
    init(content: CloudPortableContent = .shared) { self.content = content }
    @Environment(\.dismiss) private var dismiss
    @State private var failure: String?
    var body: some View {
        CloudPortableNavigation {
            List {
                if let error = failure ?? content.error { Text(error).foregroundStyle(.red) }
                Section("SQL 草稿") {
                    if content.drafts.isEmpty { Text("没有同步草稿").foregroundStyle(.secondary) }
                    ForEach(content.drafts) { draft in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(draft.database ?? "SQL").font(.headline)
                            Text(draft.sql).font(.system(.caption, design: .monospaced)).lineLimit(4)
                            Text(draft.updatedAt, style: .date).font(.caption).foregroundStyle(.secondary)
                            HStack(alignment: .firstTextBaseline) {
                                Button {
                                    NotificationCenter.default.post(name: .cloudOpenDraft, object: draft)
                                    dismiss()
                                } label: { CloudInboxActionLabel(title: "打开副本", symbol: "doc.badge.plus") }
                                Button { copy(draft.sql) } label: { CloudInboxActionLabel(title: "复制 SQL", symbol: "doc.on.doc") }
                                Button(role: .destructive) { perform { try content.removeDraft(draft.id) } } label: {
                                    CloudInboxActionLabel(title: "删除同步草稿", symbol: "trash")
                                }
                            }.buttonStyle(.borderless)
                        }
                    }
                }
                Section("Elasticsearch 请求历史") {
                    if content.history.isEmpty { Text("没有请求历史").foregroundStyle(.secondary) }
                    ForEach(content.history) { item in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(item.text).font(.system(.caption, design: .monospaced)).lineLimit(4)
                            HStack(alignment: .firstTextBaseline) {
                                Button { copy(item.text) } label: { CloudInboxActionLabel(title: "复制请求", symbol: "doc.on.doc") }
                                Button(role: .destructive) { perform { try content.removeHistory(item.id) } } label: {
                                    CloudInboxActionLabel(title: "删除请求历史", symbol: "trash")
                                }
                            }.buttonStyle(.borderless)
                        }
                    }
                }
            }
            #if os(macOS)
            .scrollContentBackground(.hidden)
            .background(Color(nsColor: .queryCraftCanvas))
            #endif
            .navigationTitle("同步草稿与历史")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
        #if os(macOS)
        .frame(minWidth: 540, minHeight: 420)
        .background(Color(nsColor: .queryCraftCanvas))
        #endif
    }
    private func perform(_ action: () throws -> Void) { do { try action(); failure = nil } catch { failure = error.localizedDescription } }
    private func copy(_ text: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string)
        #else
        UIPasteboard.general.string = text
        #endif
    }
}

extension Notification.Name {
    static let cloudOpenDraft = Notification.Name("QueryCraftCloudOpenDraft")
}

private struct CloudInboxActionLabel: View {
    let title: String
    let symbol: String
    var body: some View {
        Label(title, systemImage: symbol)
            #if os(iOS)
            .labelStyle(.iconOnly)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
            #endif
    }
}
