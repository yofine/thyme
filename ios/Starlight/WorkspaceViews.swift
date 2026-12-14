import SwiftUI

struct PanelHeader: View {
    var title: String
    var closeIcon: String = "chevron.left"
    var close: () -> Void
    var body: some View {
        ZStack {
            Text(title).font(.system(size: 17, weight: .semibold))
            HStack { CircleControl(icon: closeIcon, label: "返回", action: close); Spacer() }
        }.padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 18)
    }
}
struct ConnectorsView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var service: ServiceConnector?
    @State private var phoneConnector: PhoneCapability?
    @State private var custom = false
    #if DEBUG
    @State private var developmentCredentials = false
    #endif
    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: "连接器", close: { dismiss() })
            HStack { Image(systemName: "magnifyingglass"); TextField("搜索", text: $search).textFieldStyle(.plain) }.font(.system(size: 17)).foregroundStyle(Theme.secondary).padding(12).background(Theme.chrome, in: Capsule()).padding(.horizontal, 16)
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    connectorGroup("已连接", enabled: true)
                    connectorGroup("可用", enabled: false)
                    VStack(alignment: .leading, spacing: 10) {
                        caption("第三方账号")
                        VStack(spacing: 0) {
                            ForEach(ServiceConnector.allCases.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }) { provider in
                                row(provider.icon, provider.name, actionTitle: provider.connection(in: store.config) == nil ? "连接" : "已连接") { service = provider }
                                if provider != ServiceConnector.allCases.last { Divider().padding(.leading, 66) }
                            }
                        }.background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
                    }
                    if let notice = store.connectorNotice { Text(notice).font(.subheadline).foregroundStyle(Theme.green) }
                    DisclosureGroup("高级 · 自定义 MCP") {
                        row("puzzlepiece.extension", "管理自定义连接", actionTitle: "打开") { custom = true }
                    }.font(.subheadline).foregroundStyle(Theme.secondary)
                    #if DEBUG
                    Button("开发凭证") { developmentCredentials = true }.font(.caption).foregroundStyle(Theme.tertiary)
                    #endif
                    Text("连接状态表示已在此设备启用。系统权限在首次执行时申请，每次 Agent 操作仍需确认。").font(.system(size: 13)).foregroundStyle(Theme.tertiary).lineSpacing(4)
                }.padding(16).padding(.top, 12)
            }
        }.background(Theme.canvas).foregroundStyle(Theme.ink)
            .sheet(item: $service) { ConnectorAuthorizationSheet(provider: $0).environmentObject(store) }
            .sheet(item: $phoneConnector) { ConnectorDetailView(capability: $0).environmentObject(store).presentationDetents([.medium, .large]).presentationDragIndicator(.visible) }
            .sheet(isPresented: $custom) { MCPConnectionView(preset: .custom).environmentObject(store).presentationDetents([.large]).presentationDragIndicator(.visible) }
            #if DEBUG
            .navigationDestination(isPresented: $developmentCredentials) {
                ConnectorDevelopmentView().environmentObject(store)
                #if os(iOS)
                    .toolbar(.hidden, for: .navigationBar)
                #endif
            }
            #endif
    }
    @ViewBuilder private func connectorGroup(_ title: String, enabled: Bool) -> some View {
        let matches = PhoneCapability.allCases.filter { store.config.agent.phone.contains($0.rawValue) == enabled && (search.isEmpty || $0.title.localizedCaseInsensitiveContains(search)) }
        if !matches.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                caption(title)
                VStack(spacing: 0) {
                    ForEach(matches) { e in
                        row(e.icon, e.title, actionTitle: enabled ? nil : "连接") { phoneConnector = e }
                        if e != matches.last { Divider().padding(.leading, 66) }
                    }
                }.background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
            }
        }
    }
    private func caption(_ text: String) -> some View { Text(text).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.tertiary).padding(.leading, 4) }
    private func row(_ icon: String, _ title: String, actionTitle: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 24)).foregroundStyle(Theme.ink).frame(width: 36, height: 36).background(Theme.muted, in: RoundedRectangle(cornerRadius: 9))
                Text(title).font(.system(size: 17)); Spacer()
                if let actionTitle { Text(actionTitle).font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.accent) }
                else { Image(systemName: "chevron.right").font(.system(size: 13)).foregroundStyle(Theme.tertiary) }
            }.padding(15).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(store.busy)
    }
}
struct ConnectorDetailView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    var capability: PhoneCapability
    @State private var error: String?
    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: capability.title, close: { dismiss() })
            ScrollView {
                VStack(spacing: 28) {
                    Image(systemName: capability.icon).font(.system(size: 38, weight: .light)).frame(width: 80, height: 80).background(Theme.chrome, in: RoundedRectangle(cornerRadius: 18))
                    VStack(spacing: 10) { Text(capability.title).font(.system(size: 28, weight: .semibold)); Text("让阿哈连接你的日常").foregroundStyle(Theme.secondary) }
                    VStack(alignment: .leading, spacing: 28) {
                        Label(capability.detail, systemImage: capability.icon)
                        Label("每一次访问，都先征求你的确认", systemImage: "hand.raised")
                        Label("凭证保存在此设备的系统钥匙串", systemImage: "lock.shield")
                    }.font(.system(size: 16)).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 24)
                    if let error { Text(error).font(.caption).foregroundStyle(Theme.warning) }
                }.padding(24)
            }
            Button {
                var next = store.config; let key = capability.rawValue
                if next.agent.phone.contains(key) { next.agent.phone.removeAll { $0 == key } } else { next.agent.phone.append(key) }
                Task {
                    do {
                        if next.agent.phone.contains(key) { try await PhoneBridge().authorize(capability) }
                        try store.save(next); dismiss()
                    } catch { self.error = error.localizedDescription }
                }
            } label: { Text(store.config.agent.phone.contains(capability.rawValue) ? "断开连接" : "继续连接").font(.system(size: 17, weight: .semibold)).frame(maxWidth: .infinity).padding(.vertical, 16).foregroundStyle(Theme.onAccent).background(Theme.accent, in: Capsule()) }.buttonStyle(.plain).disabled(store.busy).padding(24)
        }.background(Theme.canvas)
    }
}
struct FeedView: View {
    @EnvironmentObject private var store: AppStore
    private var completed: [Conversation] { store.conversations.filter { $0.status != "执行中" && $0.status != "失败" && $0.status != "已停止" && $0.messages.contains { $0.role == "assistant" && !$0.text.isEmpty } }.sorted { $0.updatedAt > $1.updatedAt } }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("动态").font(.system(size: 24, weight: .semibold))
                Button { store.tab = 0; store.draft = "帮我梳理今天的日程和待办，给出最重要的下一步。" } label: {
                    HStack { Image(systemName: "sparkles"); Text("给今天一个清晰的开始"); Spacer(); Image(systemName: "arrow.up.right") }.font(.system(size: 15)).padding(12).background(Theme.chrome, in: Capsule())
                }.buttonStyle(.plain)
                if completed.isEmpty { Text("完成任务后，你的最新结果会出现在这里。").font(.system(size: 16)).foregroundStyle(Theme.tertiary).padding(.top, 28) }
                ForEach(completed) { chat in
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .top, spacing: 14) {
                            Image(systemName: "sparkles").font(.system(size: 26)).foregroundStyle(Theme.secondary).frame(width: 34)
                            VStack(alignment: .leading, spacing: 10) {
                                Text(chat.title).font(.system(size: 17, weight: .semibold))
                                Text(.init(chat.messages.last(where: { $0.role == "assistant" })?.text ?? "")).font(.system(size: 16)).foregroundStyle(Theme.secondary).lineSpacing(5).lineLimit(6)
                            }
                        }
                        HStack { Button { store.select(chat.id) } label: { Label("继续讨论", systemImage: "bubble.left").font(.system(size: 14)) }.buttonStyle(.plain).disabled(store.busy); Spacer(); Text(chat.updatedAt.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: Locale(identifier: "zh_CN")))).font(.system(size: 12)).foregroundStyle(Theme.tertiary) }
                        Divider().padding(.top, 10)
                    }
                }
            }.padding(16).padding(.top, 20)
        }
    }
}
struct IdeasView: View {
    @EnvironmentObject private var store: AppStore
    private let sections: [(String, [(String, String, String, String)])] = [
        ("日常与效率", [("calendar", "为重要的事留出时间", "整理未来七天的日程，找到适合专注工作的时段。", "查看我未来七天的日历，找出适合安排专注工作的时段。"), ("checklist", "把想法变成下一步", "把一件想做的事拆成今天就能开始的行动。", "帮我把今天最重要的事情整理成一个可执行的计划。")]),
        ("探索与创造", [("desktopcomputer", "让云电脑帮你跑一趟", "浏览网页、查找信息，在你的沙箱中完成操作。", "请在云电脑打开 https://example.com，截图并描述页面。"), ("lightbulb", "一起想清楚", "比较几个选择，发现取舍和容易忽略的细节。", "我有一个选择想请你帮我分析，请先问我需要做什么决定。"), ("doc.text", "整理一份材料", "附上一份文本，提炼要点和可执行的建议。", "我想整理一份材料，请等我添加文本附件后再总结。")])]
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                Text("点子").font(.system(size: 24, weight: .semibold))
                ForEach(sections, id: \.0) { section in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(section.0).font(.system(size: 16, weight: .semibold)).padding(.bottom, 12)
                        ForEach(section.1, id: \.1) { item in
                            Button { store.tab = 0; store.draft = item.3 } label: {
                                HStack(alignment: .top, spacing: 16) {
                                    Image(systemName: item.0).font(.system(size: 27, weight: .light)).foregroundStyle(Theme.secondary).frame(width: 34).padding(.top, 3)
                                    VStack(alignment: .leading, spacing: 7) { Text(item.1).font(.system(size: 17, weight: .semibold)); Text(item.2).font(.system(size: 15)).foregroundStyle(Theme.secondary).lineSpacing(4) }
                                    Spacer(minLength: 0)
                                }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 15)
                            }.buttonStyle(.plain)
                            if item.1 != section.1.last?.1 { Divider().padding(.leading, 50) }
                        }
                    }
                }
            }.padding(16).padding(.top, 20)
        }
    }
}
private struct LocalGoal: Codable, Identifiable {
    var id = UUID()
    var title: String
    var category: String
    var complete = false
}
struct GoalsView: View {
    @EnvironmentObject private var store: AppStore
    @AppStorage("starlight.goals") private var savedGoals = "[]"
    private let categories = ["健康与健身", "人际关系", "财务", "职业", "兴趣爱好", "生产力", "其他"]
    private var goals: [LocalGoal] { (try? JSONDecoder().decode([LocalGoal].self, from: Data(savedGoals.utf8))) ?? [] }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("目标").font(.system(size: 24, weight: .semibold))
                VStack(alignment: .leading, spacing: 16) {
                    Text("追踪").font(.system(size: 17, weight: .semibold))
                    if goals.isEmpty { Text("尚未追踪任何内容").font(.system(size: 17)).foregroundStyle(Theme.tertiary) }
                    ForEach(goals) { goal in
                        HStack(spacing: 12) {
                            Button { var next = goals; if let i = next.firstIndex(where: { $0.id == goal.id }) { next[i].complete.toggle(); save(next) } } label: { Image(systemName: goal.complete ? "checkmark.circle.fill" : "circle").font(.system(size: 24)).foregroundStyle(goal.complete ? Theme.green : Theme.secondary) }.buttonStyle(.plain).accessibilityLabel(goal.complete ? "标为未完成" : "完成目标")
                            VStack(alignment: .leading, spacing: 5) { Text(goal.title).font(.system(size: 17)).strikethrough(goal.complete); Text(goal.category).font(.caption).foregroundStyle(Theme.tertiary) }
                            Spacer()
                            Menu { Button("让 Agent 制定计划") { store.tab = 0; store.draft = "我的目标是：\(goal.title)。请帮我制定一份可执行的计划。" }; Button("删除", role: .destructive) { save(goals.filter { $0.id != goal.id }) } } label: { Image(systemName: "ellipsis").frame(width: 32, height: 36) }.disabled(store.busy)
                        }
                    }
                }.padding(.vertical, 8)
                Divider()
                VStack(alignment: .leading, spacing: 12) {
                    Label("创建目标", systemImage: "plus").font(.system(size: 18, weight: .semibold))
                    Text("选一个方向，记录你想做成的事。目标保存在此设备，完成进度由你更新。").font(.system(size: 16)).foregroundStyle(Theme.secondary).lineSpacing(4)
                }
                VStack(spacing: 0) {
                    ForEach(categories, id: \.self) { value in
                        Button { store.navigate(.goal(value)) } label: { HStack { Text(value).font(.system(size: 17)); Spacer(); Image(systemName: "plus").font(.system(size: 21, weight: .light)) }.padding(.vertical, 13) }.buttonStyle(.plain)
                    }
                }
            }.padding(16).padding(.top, 20)
        }
    }
    private func save(_ next: [LocalGoal]) { if let data = try? JSONEncoder().encode(next), let text = String(data: data, encoding: .utf8) { savedGoals = text } }
}
struct GoalEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("starlight.goals") private var savedGoals = "[]"
    var category: String
    @State private var title = ""
    @State private var error: String?
    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: "创建目标", close: { dismiss() })
            VStack(alignment: .leading, spacing: 24) {
                Text(category).font(.system(size: 24, weight: .semibold))
                TextField("你想做成什么？", text: $title).textFieldStyle(.plain).padding(16).background(Theme.chrome, in: RoundedRectangle(cornerRadius: 14))
                if let error { Text(error).font(.caption).foregroundStyle(Theme.warning) }
                Button("保存目标") {
                    do {
                        var goals = try JSONDecoder().decode([LocalGoal].self, from: Data(savedGoals.utf8))
                        goals.append(LocalGoal(title: title.trimmingCharacters(in: .whitespacesAndNewlines), category: category))
                        savedGoals = String(decoding: try JSONEncoder().encode(goals), as: UTF8.self); dismiss()
                    } catch { self.error = error.localizedDescription }
                }.buttonStyle(.borderedProminent).tint(Theme.accent).foregroundStyle(Theme.onAccent).controlSize(.large).disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }.background(Theme.canvas)
    }
}
struct LibraryView: View {
    @EnvironmentObject private var store: AppStore
    @State private var segment = 0
    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                HStack(spacing: 4) {
                    ForEach(0..<2) { value in
                        Button { segment = value } label: { Text(value == 0 ? "构件" : "影音内容").font(.system(size: 16, weight: .semibold)).frame(maxWidth: .infinity).padding(.vertical, 11).background(segment == value ? Theme.muted : Color.clear, in: Capsule()) }.buttonStyle(.plain)
                    }
                }.padding(4).background(Theme.surface, in: Capsule()).overlay(Capsule().stroke(Theme.border))
                if segment == 0 {
                    let chats = store.conversations.filter { $0.messages.contains { $0.role == "assistant" && !$0.text.isEmpty } }.sorted { $0.updatedAt > $1.updatedAt }
                    if chats.isEmpty { Text("完成第一段对话后，回答会出现在这里。").font(.system(size: 16)).foregroundStyle(Theme.tertiary).padding(.top, 35) }
                    ForEach(chats) { chat in
                        HStack(spacing: 16) {
                            Image(systemName: "doc.text").font(.system(size: 30, weight: .light)).foregroundStyle(Theme.secondary).frame(width: 40)
                            Button { store.select(chat.id) } label: { VStack(alignment: .leading, spacing: 7) { Text(chat.title).font(.system(size: 17)).lineLimit(2); Text("文本 · " + chat.updatedAt.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: Locale(identifier: "zh_CN")))).font(.system(size: 12)).foregroundStyle(Theme.tertiary) }.frame(maxWidth: .infinity, alignment: .leading) }.buttonStyle(.plain).disabled(store.busy)
                            Menu { Button("打开对话") { store.select(chat.id) }.disabled(store.busy); ShareLink(item: "# \(chat.title)\n\n" + chat.messages.filter { $0.role == "assistant" }.map(\.text).joined(separator: "\n\n")) { Label("分享文本", systemImage: "square.and.arrow.up") } } label: { Image(systemName: "ellipsis").rotationEffect(.degrees(90)).frame(width: 30, height: 44) }.accessibilityLabel("资源操作")
                        }.padding(.vertical, 8)
                    }
                } else if let data = store.screenshot {
                    ScreenshotImage(data: data).clipShape(RoundedRectangle(cornerRadius: 18))
                    Text("当前会话的云电脑截图").font(.caption).foregroundStyle(Theme.tertiary)
                } else { Text("暂无影音内容").font(.system(size: 16)).foregroundStyle(Theme.tertiary).padding(.top, 35) }
            }.padding(16).padding(.top, 20)
        }
    }
}
struct HistoryView: View {
    @EnvironmentObject private var store: AppStore
    @State private var search = ""
    var body: some View {
        VStack(spacing: 20) {
            PanelHeader(title: "侧聊", closeIcon: "chevron.right", close: { store.closeHistory() })
            Button { store.tab = 0; store.closeHistory() } label: { HStack { Text("主聊").font(.system(size: 17, weight: .semibold)); Spacer(); Image(systemName: "checkmark") }.padding(17).background(Theme.muted, in: Capsule()) }.buttonStyle(.plain)
            Divider()
            HStack { Text("侧聊").font(.system(size: 13)).foregroundStyle(Theme.tertiary); Spacer(); Text("\(store.conversations.count)").font(.caption).foregroundStyle(Theme.tertiary) }
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(store.conversations.filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) }.sorted { $0.updatedAt > $1.updatedAt }) { chat in
                        Button { store.select(chat.id) } label: { HStack { Text(chat.title).font(.system(size: 17)).lineLimit(2); Spacer(); if store.activeID == chat.id { Circle().fill(Theme.accent).frame(width: 6, height: 6) } }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 15) }.buttonStyle(.plain).disabled(store.busy)
                            .contextMenu { Button("删除对话", role: .destructive) { store.deleteConversation(chat.id) }.disabled(store.busy) }
                    }
                }
            }
            HStack(spacing: 12) {
                CircleControl(icon: "gearshape", label: "设置") { store.navigate(.settings) }.disabled(store.busy)
                HStack { Image(systemName: "magnifyingglass"); TextField("搜索", text: $search).textFieldStyle(.plain) }.font(.system(size: 16)).foregroundStyle(Theme.secondary).padding(12).background(Theme.chrome, in: Capsule())
                CircleControl(icon: "square.and.pencil", label: "新对话") { store.newConversation(); store.tab = 0 }.disabled(store.busy)
            }.padding(.bottom, 12)
        }.padding(.horizontal, 16).background(Theme.canvas).foregroundStyle(Theme.ink)
    }
}

struct MCPConnectionView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    var preset: MCPPreset
    @State private var candidate = MCPConfig()
    @State private var originalID: String?
    @State private var probe: MCPProbe?
    @State private var working = false
    @State private var error: String?
    @State private var saved = false
    private var existing: [MCPConfig] { store.config.agent.connectors.filter { connector in
        let host = URL(string: connector.url)?.host ?? ""
        switch preset {
        case .custom: return true
        case .dingtalk: return host == "mcp-gw.dingtalk.com"
        case .luckin, .mcdonalds: return host == URL(string: preset.endpoint)?.host
        }
    } }
    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: preset.title, close: { dismiss() })
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    HStack(spacing: 14) {
                        Image(systemName: preset.icon).font(.system(size: 28, weight: .light)).frame(width: 52, height: 52).background(Theme.chrome, in: RoundedRectangle(cornerRadius: 12))
                        VStack(alignment: .leading, spacing: 5) {
                            Text(preset.title).font(.system(size: 24, weight: .semibold))
                            Text(saved ? "已验证并保存" : originalID == nil ? "尚未连接" : "已配置 · 待本次验证").font(.caption).foregroundStyle(saved ? Theme.green : Theme.secondary)
                        }
                    }
                    if !existing.isEmpty {
                        Menu("管理已有连接") {
                            ForEach(existing) { connector in Button(connector.name) { load(connector) } }
                            Button("新增连接") { load(MCPConfig(name: preset.title, url: preset.endpoint)) }
                        }
                    }
                    QuietCard {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("1 · 授权你的账号").font(.system(size: 16, weight: .semibold))
                            Text(preset.guidance).font(.system(size: 14)).foregroundStyle(Theme.secondary).lineSpacing(4)
                            if let portal = preset.portal { Link("前往官方平台登录", destination: portal).foregroundStyle(Theme.accent) }
                        }
                    }
                    QuietCard {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("2 · 验证并连接").font(.system(size: 16, weight: .semibold))
                            TextField("连接名称", text: $candidate.name).textFieldStyle(.roundedBorder)
                            if preset == .dingtalk { SecureField("完整 MCP 地址（含 key）", text: $candidate.url).textFieldStyle(.roundedBorder) }
                            else if preset == .custom { TextField("HTTPS MCP 地址", text: $candidate.url).textFieldStyle(.roundedBorder) }
                            else { Text(candidate.url).font(.caption).foregroundStyle(Theme.secondary).textSelection(.enabled) }
                            if preset != .dingtalk { SecureField("MCP Token", text: $candidate.token).textFieldStyle(.roundedBorder) }
                            Text("凭证存入系统钥匙串，传给你配置的 Runtime。验证只读取工具目录，不点餐、不发送消息。").font(.caption).foregroundStyle(Theme.tertiary).lineSpacing(4)
                        }.autocorrectionDisabled()
                        #if os(iOS)
                            .textInputAutocapitalization(.never)
                        #endif
                    }
                    if let error { Text(error).font(.system(size: 14)).foregroundStyle(Theme.warning) }
                    if let probe {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("可用工具 · \(probe.tools.count)").font(.system(size: 16, weight: .semibold))
                            ForEach(probe.tools) { tool in
                                VStack(alignment: .leading, spacing: 5) { Text(tool.name).font(.system(size: 14, weight: .medium)); Text(tool.description).font(.caption).foregroundStyle(Theme.secondary).lineLimit(3) }
                                Divider()
                            }
                            Text("Agent 将加载这些真实工具；每次调用前显示操作确认。").font(.caption).foregroundStyle(Theme.secondary)
                        }
                    }
                    if originalID != nil {
                        Button("解除此连接", role: .destructive) {
                            do { var next = store.config; next.agent.connectors.removeAll { $0.id == originalID }; try store.save(next); dismiss() }
                            catch { self.error = error.localizedDescription }
                        }.disabled(working || store.busy)
                        Text("本机解除后，请在官方平台撤销或重置 Token，以撤销该账号的授权。").font(.caption).foregroundStyle(Theme.tertiary)
                    }
                }.padding(20)
            }
            Button {
                working = true; error = nil; saved = false; probe = nil
                let checking = candidate
                Task {
                    defer { working = false }
                    do {
                        let result = try await store.probeConnector(checking)
                        guard !result.tools.isEmpty else { throw APIError.message("连接成功但没有可用工具，请检查账号权限；尚未保存") }
                        var next = store.config
                        next.agent.connectors.removeAll { $0.id == originalID || $0.id == checking.id }
                        guard next.agent.connectors.count < 12 else { throw APIError.message("最多十二个 MCP 连接器") }
                        next.agent.connectors.append(checking); try store.save(next)
                        originalID = checking.id; probe = result; saved = true
                    } catch { self.error = error.localizedDescription }
                }
            } label: {
                HStack { if working { ProgressView().tint(.white) }; Text(working ? "正在读取工具目录…" : "验证并保存连接").font(.system(size: 16, weight: .semibold)) }.frame(maxWidth: .infinity).padding(16)
            }.buttonStyle(.plain).foregroundStyle(Theme.onAccent).background(Theme.accent, in: RoundedRectangle(cornerRadius: 10)).padding(20)
                .disabled(working || store.busy || candidate.name.isEmpty || candidate.url.isEmpty || (store.config.cloud == nil && store.config.runtimeToken.isEmpty) || ((preset == .luckin || preset == .mcdonalds) && candidate.token.isEmpty))
        }.background(Theme.canvas).foregroundStyle(Theme.ink)
            .onAppear { if let connector = existing.first { load(connector) } else { load(MCPConfig(name: preset.title, url: preset.endpoint)) } }
            .onChange(of: candidate) { _, _ in probe = nil; saved = false }
    }
    private func load(_ connector: MCPConfig) {
        candidate = connector; originalID = store.config.agent.connectors.contains { $0.id == connector.id } ? connector.id : nil
        probe = nil; error = nil; saved = false
    }
}
