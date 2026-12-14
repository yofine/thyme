import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: "设置", close: { dismiss() })
            ScrollView {
                VStack(spacing: 24) {
                    VStack(spacing: 0) {
                        row("sparkles", "模型", detail: store.config.agent.provider.apiKey.isEmpty ? "选择服务商与模型" : "\(store.config.agent.provider.name) · \(store.config.agent.provider.model)", route: .modelSettings)
                        Divider().padding(.leading, 58)
                        row("desktopcomputer", "云电脑", detail: store.config.cloud == nil ? "连接你自己的云电脑" : "阿里云 FC · 按需使用", route: .computer)
                        Divider().padding(.leading, 58)
                        row("square.grid.2x2", "连接器", detail: "手机能力与第三方账号授权", route: .connectors)
                    }.background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
                        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.border, lineWidth: 0.5))
                    Text("密钥保存在此设备的系统钥匙串。")
                        .font(.system(size: 12)).foregroundStyle(Theme.tertiary)
                    Text("aha · 0.1").font(.system(size: 12)).foregroundStyle(Theme.tertiary)
                        #if DEBUG
                        .contextMenu {
                            Button("开发连接") { store.navigate(.runtimeSettings) }
                            Button("导入开发配置") { store.navigate(.advancedSettings) }
                        }
                        #endif
                }.padding(20)
            }
        }.background(Theme.canvas).foregroundStyle(Theme.ink)
    }
    private func row(_ icon: String, _ title: String, detail: String, route: AppRoute) -> some View {
        Button { store.navigate(route) } label: {
            HStack(spacing: 14) {
                ActionIcon(name: icon, size: 20).frame(width: 26)
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.system(size: 16, weight: .medium))
                    Text(detail).font(.system(size: 13)).foregroundStyle(Theme.secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.tertiary)
            }.padding(16).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(store.busy)
    }
}

private func runtimeLocation(_ address: String) -> String {
    ["localhost", "127.0.0.1", "::1", "[::1]"].contains(URL(string: address)?.host ?? "") ? "本地调试" : "云端服务"
}
private func validateServiceURL(_ value: String) throws {
    guard let url = URL(string: value), let host = url.host, !host.isEmpty,
          url.scheme == "https" || (url.scheme == "http" && ["localhost", "127.0.0.1", "::1", "[::1]"].contains(host)),
          url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else {
        throw APIError.message("请输入完整的 HTTPS 地址；本地调试可使用 http://localhost。")
    }
}
private struct SettingsField: View {
    var title: String
    @Binding var text: String
    var placeholder = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 13)).foregroundStyle(Theme.secondary)
            TextField(placeholder, text: $text).autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
        }.padding(.vertical, 4)
    }
}
private struct SettingsSecretField: View {
    var title: String
    @Binding var text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 13)).foregroundStyle(Theme.secondary)
            SecureField("填写密钥", text: $text).accessibilityLabel(title).autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
        }.padding(.vertical, 4)
    }
}
private struct SettingsForm<Content: View>: View {
    var title: String
    var savingDisabled = false
    var saveTitle = "保存"
    var save: () -> Void
    @ViewBuilder var content: Content
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: title, close: { dismiss() })
            Form { content }.formStyle(.grouped).scrollContentBackground(.hidden).tint(Theme.accent)
            Button(action: save) { Text(saveTitle).font(.system(size: 16, weight: .semibold)).frame(maxWidth: .infinity).padding(16) }
                .buttonStyle(.plain).foregroundStyle(Theme.onAccent).background(Theme.accent, in: RoundedRectangle(cornerRadius: 10))
                .opacity(savingDisabled ? 0.45 : 1).disabled(savingDisabled).padding(20)
        }.background(Theme.chrome).foregroundStyle(Theme.ink)
    }
}

struct ModelSettingsView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var provider = ProviderConfig()
    @State private var error: String?
    private var preset: String { ProviderConfig.presets.first { $0.name == provider.name }?.name ?? "自定义" }
    var body: some View {
        SettingsForm(title: "模型", savingDisabled: store.busy, save: save) {
            Section {
                Picker("服务商", selection: Binding(get: { preset }, set: selectProvider)) {
                    ForEach(ProviderConfig.presets, id: \.name) { Text($0.name).tag($0.name) }
                    Text("自定义服务商").tag("自定义")
                }
                if preset == "自定义" { SettingsField(title: "服务商名称", text: $provider.name, placeholder: "我的服务商") }
                SettingsField(title: "模型", text: $provider.model, placeholder: "填写服务商提供的模型名称")
                SettingsSecretField(title: "API Key", text: $provider.apiKey)
            } footer: { Text("对话使用你选择的模型，费用由模型服务商结算。") }
            Section {
                DisclosureGroup("高级选项") {
                    SettingsField(title: "服务地址", text: $provider.baseUrl, placeholder: "https://api.example.com")
                    Picker("接口协议", selection: $provider.api) {
                        Text("OpenAI Chat Completions").tag("openai-completions")
                        Text("OpenAI Responses").tag("openai-responses")
                        Text("Anthropic Messages").tag("anthropic-messages")
                    }
                    Toggle("支持图片输入", isOn: $provider.vision)
                }
            } footer: { Text("使用自定义地址或模型时再调整。云电脑需要支持图片输入的模型。") }
            if let error { Section { Text(error).foregroundStyle(Theme.warning) } }
        }.onAppear { provider = store.config.agent.provider }
    }
    private func selectProvider(_ name: String) {
        guard name != preset else { return }
        provider = ProviderConfig.presets.first { $0.name == name }
            ?? ProviderConfig(name: "", baseUrl: "", model: "", vision: false)
        error = nil
    }
    private func save() {
        do {
            guard !provider.name.isEmpty, !provider.model.isEmpty, !provider.apiKey.isEmpty else { throw APIError.message("请填写服务商、模型名称和 API Key。") }
            try validateServiceURL(provider.baseUrl)
            if store.config.agent.desktop != nil && !provider.vision { throw APIError.message("当前已启用云电脑，请选择支持图片输入的模型，或先在云电脑设置中停用。") }
            var next = store.config; next.agent.provider = provider; try store.save(next); dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

struct RuntimeSettingsView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var token = ""
    @State private var gatewayToken = ""
    @State private var checking = false
    @State private var status: String?
    var body: some View {
        SettingsForm(title: "开发连接", savingDisabled: checking || store.busy, save: save) {
            Section {
                SettingsField(title: "连接地址", text: $address, placeholder: "https://你的-agent-服务").disabled(checking)
                SettingsSecretField(title: "访问密钥", text: $token).disabled(checking)
            } footer: { Text("开发调试时连接已有 Pi 服务。正式产品的 Agent 部署应由沙箱接入流程完成。") }
            Section {
                Button {
                    checking = true; status = nil
                    let candidate = assembled()
                    Task {
                        defer { checking = false }
                        do { status = try await store.checkConnection(candidate) }
                        catch { status = error.localizedDescription }
                    }
                } label: { HStack { Text("测试连接"); Spacer(); if checking { ProgressView() } } }.disabled(checking || token.isEmpty || address.isEmpty)
                if let status { Text(status).font(.system(size: 14)).foregroundStyle(Theme.secondary) }
            } footer: { Text("只检查服务与访问密钥，不启动云电脑或调用模型。") }
            Section {
                DisclosureGroup("高级选项") {
                    SettingsSecretField(title: "云网关访问密钥（可选）", text: $gatewayToken).disabled(checking)
                    Text("阿里云 FC 公网网关启用访问保护时填写 trafficAccessToken。") .font(.caption).foregroundStyle(Theme.secondary)
                    Text("本机开发可使用 http://localhost:8080。") .font(.caption).foregroundStyle(Theme.secondary)
                }
            }
        }.onAppear { address = store.config.runtimeURL; token = store.config.runtimeToken; gatewayToken = store.config.gatewayToken }
            .onChange(of: address) { _, _ in status = nil }.onChange(of: token) { _, _ in status = nil }.onChange(of: gatewayToken) { _, _ in status = nil }
    }
    private func assembled() -> AppConfig { var c = store.config; c.cloud = nil; c.runtimeURL = address; c.runtimeToken = token; c.gatewayToken = gatewayToken; return c }
    private func save() {
        do { try validateServiceURL(address); guard !token.isEmpty else { throw APIError.message("请填写访问密钥。") }; try store.save(assembled()); dismiss() }
        catch { status = error.localizedDescription }
    }
}

struct DesktopSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: AppStore
    @State private var region = "cn-hangzhou"
    @State private var cloud = CloudSandboxConfig()
    @State private var computer = false
    @State private var desktopTemplate = ""
    @State private var error: String?
    var body: some View {
        SettingsForm(title: "云电脑连接设置", savingDisabled: store.busy, saveTitle: "保存", save: save) {
            Section {
                SettingsField(title: "地域", text: $region, placeholder: "cn-hangzhou")
                SettingsSecretField(title: "API Key", text: $cloud.apiKey)
            } header: { Text("阿里云 FC") } footer: { Text("阿哈自动在你的沙箱中部署 Agent，无需配置服务地址。") }
            Section {
                Toggle("启用桌面操作", isOn: $computer)
                if computer { SettingsField(title: "桌面模板", text: $desktopTemplate, placeholder: "Computer Use 模板名称") }
            }
            Section {
                DisclosureGroup("高级选项") {
                    SettingsField(title: "Agent 模板", text: $cloud.template)
                    SettingsField(title: "API 地址", text: $cloud.apiUrl)
                    SettingsField(title: "沙箱域名", text: $cloud.domain)
                }
            }
            Section {
                HStack {
                    if store.busy { ProgressView().padding(.trailing, 4) }
                    Text(store.deploymentStatus).font(.system(size: 14))
                }
                if store.busy {
                    Button("取消部署") { store.stop() }
                } else if store.config.cloud != nil {
                    Button("释放运行环境") { Task { await store.releaseAgent() } }
                }
            }
            if let message = error ?? store.error { Section { Text(message).foregroundStyle(Theme.warning) } }
        }.onAppear {
            if let value = store.config.cloud { cloud = value }
            else if let value = store.config.agent.desktop {
                cloud.apiKey = value.apiKey; cloud.apiUrl = value.apiUrl; cloud.domain = value.domain
            }
            region = cloud.domain.components(separatedBy: ".").first ?? "cn-hangzhou"
            computer = store.config.agent.desktop != nil
            desktopTemplate = store.config.agent.desktop?.template ?? ""
        }.onChange(of: region) { old, value in
            for suffix in [".sandbox.aliyuncs.com", ".e2b.fc.aliyuncs.com"] {
                if cloud.domain == old + suffix { cloud.domain = value + suffix }
                if cloud.apiUrl == "https://api." + old + suffix { cloud.apiUrl = "https://api." + value + suffix }
            }
        }
    }
    private func save() {
        do {
            error = nil
            guard !cloud.apiKey.isEmpty, !cloud.template.isEmpty, !region.isEmpty else { throw APIError.message("请填写地域与沙箱 API Key") }
            try validateServiceURL(cloud.apiUrl)
            guard cloud.domain.range(of: "^[a-zA-Z0-9.-]+$", options: .regularExpression) != nil else { throw APIError.message("请检查沙箱域名") }
            if computer && (desktopTemplate.isEmpty || !store.config.agent.provider.vision) { throw APIError.message("启用云电脑需要桌面模板和支持图片输入的模型") }
            var next = store.config; next.cloud = cloud
            next.agent.desktop = computer ? DesktopConfig(apiKey: cloud.apiKey, apiUrl: cloud.apiUrl, domain: cloud.domain, template: desktopTemplate) : nil
            try store.save(next); dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

struct AdvancedSettingsView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var importing = false
    @State private var imported: AppConfig?
    @State private var error: String?
    var body: some View {
        SettingsForm(title: "导入开发配置", savingDisabled: imported == nil || store.busy, saveTitle: "应用导入配置", save: apply) {
            Section {
                Button("从文件导入配置") { importing = true }
            } footer: { Text("用于迁移或开发调试。选择 JSON 文件后，先核对下面的内容，再应用。") }
            if let imported {
                Section("待导入") {
                    LabeledContent("模型", value: "\(imported.agent.provider.name) · \(imported.agent.provider.model)")
                    LabeledContent("运行环境", value: runtimeLocation(imported.runtimeURL))
                    LabeledContent("云电脑", value: imported.agent.desktop == nil ? "未启用" : "已配置")
                    LabeledContent("手机能力", value: "\(imported.agent.phone.count) 项")
                    LabeledContent("第三方连接", value: "\(imported.agent.connectors.count) 项")
                }
                Section { Text("应用后会替换现有连接配置，保留对话记录。密钥写入此设备的系统钥匙串。") .font(.system(size: 14)).foregroundStyle(Theme.secondary) }
            }
            if let error { Section { Text(error).foregroundStyle(Theme.warning) } }
        }.fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get(); let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }
                guard (try url.resourceValues(forKeys: [.fileSizeKey])).fileSize ?? 0 < 96_000 else { throw APIError.message("配置文件过大") }
                let value = try JSONDecoder().decode(AppConfig.self, from: Data(contentsOf: url))
                try validateServiceURL(value.runtimeURL); try validateServiceURL(value.agent.provider.baseUrl)
                imported = value; error = nil
            } catch { imported = nil; self.error = error.localizedDescription }
        }
    }
    private func apply() {
        guard let imported else { return }
        do { try store.save(imported); dismiss() } catch { self.error = error.localizedDescription }
    }
}
