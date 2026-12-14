import SwiftUI

/// Curated service endpoints belong to aha; users do not configure MCP transport.
enum ServiceConnector: String, CaseIterable, Identifiable {
    case mcdonalds, luckin
    var id: String { rawValue }
    var name: String { self == .mcdonalds ? "麦当劳中国" : "瑞幸咖啡" }
    var icon: String { self == .mcdonalds ? "fork.knife" : "cup.and.saucer" }
    var summary: String { self == .mcdonalds ? "活动、会员权益与点餐服务" : "门店、菜单与咖啡订单" }
    var endpoint: String { self == .mcdonalds ? "https://mcp.mcd.cn" : "https://gwmcp.lkcoffee.com/order/user/mcp" }
    func connection(in config: AppConfig) -> MCPConfig? {
        config.agent.connectors.first { $0.url.trimmingCharacters(in: CharacterSet(charactersIn: "/")) == endpoint }
    }
    func preparedConnection() throws -> MCPConfig? {
        #if DEBUG
        guard let token = try ConnectorDevelopmentCredentials.load()[rawValue], !token.isEmpty else { return nil }
        return MCPConfig(name: name, url: endpoint, token: token)
        #else
        // Replace the development credential source with the hosted Connector service before release.
        return nil
        #endif
    }
}

#if DEBUG
enum ConnectorDevelopmentCredentials {
    private static let account = "connector-development-tokens"
    static func load() throws -> [String: String] { try SecureStore.read([String: String].self, account: account) ?? [:] }
    static func save(_ values: [String: String]) throws {
        var clean: [String: String] = [:]
        for provider in ServiceConnector.allCases {
            let token = (values[provider.rawValue] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard token.utf8.count <= 4096, token.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else {
                throw APIError.message("\(provider.name) Token 格式无效，请粘贴完整的 MCP Token")
            }
            if !token.isEmpty { clean[provider.rawValue] = token }
        }
        try SecureStore.write(clean, account: account)
    }
}

struct ConnectorDevelopmentView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var values: [String: String] = [:]
    @State private var error: String?
    @State private var loaded = false
    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: "Connector 开发凭证", close: { dismiss() })
            Form {
                Section {
                    ForEach(ServiceConnector.allCases) { provider in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(provider.name).font(.headline)
                            SecureField("粘贴 MCP Token", text: Binding(get: { values[provider.rawValue] ?? "" }, set: { values[provider.rawValue] = $0 }))
                                .accessibilityLabel("\(provider.name) MCP Token").autocorrectionDisabled()
                                #if os(iOS)
                                .textInputAutocapitalization(.never)
                                #endif
                        }.padding(.vertical, 6)
                    }
                } footer: {
                    Text("仅开发版本可见。Token 单独保存在当前设备的系统钥匙串，不写入代码或安装包。保存不会调用外部服务，也不会启用连接。留空可清除该服务的开发凭证。")
                }
                Section {
                    Text("返回连接器列表，点击服务并确认连接后，才会读取工具目录并接入 Agent。更换凭证会断开旧连接，需重新验证。")
                    Text("正式发布前将凭证来源迁移到 Connector 服务端。这里的 Token 仅用于当前凭证所属账号的开发联调，不代表其他用户已经授权。")
                }.font(.caption).foregroundStyle(Theme.secondary)
                if let error { Section { Text(error).foregroundStyle(Theme.warning) } }
            }.scrollContentBackground(.hidden)
            Button("保存开发凭证") {
                do {
                    let old = try ConnectorDevelopmentCredentials.load()
                    try ConnectorDevelopmentCredentials.save(values)
                    do {
                        let saved = try ConnectorDevelopmentCredentials.load()
                        var next = store.config
                        for provider in ServiceConnector.allCases where old[provider.rawValue] != saved[provider.rawValue] {
                            if let connection = provider.connection(in: next) { next.agent.connectors.removeAll { $0.id == connection.id } }
                        }
                        if next != store.config { try store.save(next) }
                    } catch { try? ConnectorDevelopmentCredentials.save(old); throw error }
                    store.connectorNotice = "开发凭证已保存，请选择服务验证连接"; dismiss()
                } catch { self.error = error.localizedDescription }
            }.buttonStyle(.borderedProminent).tint(Theme.accent).controlSize(.large).padding(20).disabled(store.busy || !loaded)
        }.background(Theme.canvas).foregroundStyle(Theme.ink)
            .onAppear {
                do { values = try ConnectorDevelopmentCredentials.load(); loaded = true }
                catch { self.error = error.localizedDescription }
            }
    }
}
#endif

struct ConnectorAuthorizationSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let provider: ServiceConnector
    @State private var error: String?
    @State private var ready = false
    @State private var working = false
    @State private var operation: Task<Void, Never>?
    private var existing: MCPConfig? { provider.connection(in: store.config) }
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text(provider.name).font(.headline)
                Spacer()
                Button { operation?.cancel(); dismiss() } label: { Image(systemName: "xmark").frame(width: 44, height: 44) }.accessibilityLabel("关闭连接面板")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Image(systemName: provider.icon).font(.system(size: 34)).frame(width: 72, height: 72).background(Theme.chrome, in: RoundedRectangle(cornerRadius: 20))
                    Text(provider.summary).font(.title2)
                    Text(existing != nil ? "此设备已启用连接" : ready ? "连接后，阿哈可以使用此服务提供的工具。" : "服务尚未就绪，请稍后再试。")
                        .foregroundStyle(Theme.secondary)
                    Label("连接时只检查可用工具，不点餐、不支付", systemImage: "checklist")
                    Label("每次工具调用都先由你确认", systemImage: "hand.raised")
                    #if DEBUG
                    Text(ready ? "开发联调：使用当前配置的 MCP Token 所属账号。本次确认仅允许 aha 使用该连接，不是第三方 OAuth 授权。" : "开发者可在连接器列表底部的「开发凭证」中配置 Token。")
                        .font(.caption).foregroundStyle(Theme.tertiary)
                    #endif
                    if existing != nil {
                        Button("断开连接", role: .destructive) {
                            do {
                                var config = store.config
                                config.agent.connectors.removeAll { $0.id == existing?.id }
                                try store.save(config); store.connectorNotice = "\(provider.name)已断开"; dismiss()
                            } catch { self.error = error.localizedDescription }
                        }.disabled(working || store.busy)
                    }
                    if let error { Text(error).font(.caption).foregroundStyle(Theme.warning) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            Button(action: connect) {
                HStack { if working { ProgressView().tint(Theme.onAccent) }; Text(working ? "正在验证连接…" : existing == nil ? "确认连接" : "重新验证连接") }
                    .font(.system(size: 16, weight: .semibold)).frame(maxWidth: .infinity).padding(16)
            }.buttonStyle(.plain).foregroundStyle(Theme.onAccent).background(Theme.accent, in: RoundedRectangle(cornerRadius: 14))
                .disabled(!ready || working || store.busy).opacity(ready ? 1 : 0.45)
        }.padding(24).background(Theme.canvas).foregroundStyle(Theme.ink)
            .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
            .interactiveDismissDisabled(working).onDisappear { operation?.cancel() }
            .onAppear {
                do { ready = try provider.preparedConnection() != nil || existing != nil }
                catch { self.error = error.localizedDescription }
            }
    }
    private func connect() {
        working = true; error = nil
        operation = Task {
            defer { working = false }
            do {
                guard let connection = try provider.preparedConnection() ?? existing else { throw APIError.message("服务尚未就绪") }
                let catalog = try await store.probeConnector(connection)
                try Task.checkCancellation()
                guard !catalog.tools.isEmpty else { throw APIError.message("此凭证没有可用工具，连接未启用") }
                var config = store.config
                if let old = existing { config.agent.connectors.removeAll { $0.id == old.id } }
                guard config.agent.connectors.count < 12 else { throw APIError.message("连接数量已达上限，请先断开一个连接") }
                config.agent.connectors.append(connection); try store.save(config)
                store.connectorNotice = "\(provider.name)已连接 · \(catalog.tools.count) 个可用工具"; dismiss()
            } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
        }
    }
}
