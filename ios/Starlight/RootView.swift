#if os(macOS)
import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        NavigationStack(path: $store.navigationPath) {
            ZStack {
                if store.showingHistory {
                    HistoryView().transition(.move(edge: .leading)).zIndex(1)
                } else {
                    shell.transition(.move(edge: .trailing))
                }
            }
            .clipped()
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: store.showingHistory)
            .navigationDestination(for: AppRoute.self) { route in
                Group {
                    switch route {
                    case .settings: SettingsView()
                    case .computer: ComputerPanel()
                    case .connectors: ConnectorsView()
                    case .modelSettings: ModelSettingsView()
                    case .runtimeSettings: RuntimeSettingsView()
                    case .desktopSettings: DesktopSettingsView()
                    case .advancedSettings: AdvancedSettingsView()
                    case .attachments: AttachmentsView()
                    case .connector(let capability): ConnectorDetailView(capability: capability)
                    case .mcp(let preset): MCPConnectionView(preset: preset)
                    case .goal(let category): GoalEditorView(category: category)
                    }
                }.background(Theme.canvas).foregroundStyle(Theme.ink)
                #if os(iOS)
                    .toolbar(.hidden, for: .navigationBar)
                #endif
            }
            #if os(iOS)
                .toolbar(.hidden, for: .navigationBar)
            #endif
        }.tint(Theme.accent)
        .sheet(isPresented: $store.importAttachment) {
            AttachmentDrawer().environmentObject(store).presentationDetents([.height(430), .large]).presentationDragIndicator(.visible)
        }
    }
    private var shell: some View {
        VStack(spacing: 0) {
            header
            if let error = store.error {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.circle").foregroundStyle(Theme.warning)
                    Text(error).font(.caption).textSelection(.enabled)
                    Spacer(minLength: 0)
                    Button { store.error = nil } label: { Image(systemName: "xmark").frame(width: 28, height: 28) }.buttonStyle(.plain).accessibilityLabel("关闭提示")
                }.padding(12).background(Theme.accent.opacity(0.07)).padding(.horizontal, 16).padding(.top, 8)
            }
            Group {
                switch store.tab {
                case 1: FeedView()
                case 2: IdeasView()
                case 3: GoalsView()
                case 4: LibraryView()
                default: ChatView(openComputer: { store.navigate(.computer) })
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            if store.tab == 0 { composer }
            tabbar
        }.background(Theme.canvas).foregroundStyle(Theme.ink)
    }
    private var header: some View {
        HStack(spacing: 10) {
            CircleControl(icon: "sidebar.left", label: "对话历史") { store.openHistory() }.disabled(store.busy)
            AhaMark(size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text("aha").font(.system(size: 19, weight: .semibold)).tracking(-0.6)
                Text(store.current?.title == "新对话" ? "和阿哈一起，把想法变成行动" : store.current?.title ?? "阿哈")
                    .font(.system(size: 11)).foregroundStyle(Theme.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            CircleControl(icon: "gearshape", label: "设置") { store.navigate(.settings) }.disabled(store.busy)
        }.padding(.horizontal, 16).padding(.vertical, 10).background(Theme.canvas)
        .overlay(alignment: .bottom) { Divider().opacity(0.45) }
    }
    private var composer: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !store.attachments.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) { HStack { ForEach(store.attachments) { item in AttachmentChip(attachment: item, remove: { store.removeAttachment(item.id) }) } } }
            }
            TextField(store.busy ? "先写下一个想法…" : "发消息，或交给阿哈一件事…", text: $store.draft, axis: .vertical)
                .lineLimit(1...5).textFieldStyle(.plain).font(.system(size: 16)).padding(.top, 4)
                .submitLabel(.send).onSubmit { store.send() }.accessibilityLabel("任务输入")
            HStack(spacing: 8) {
                CircleControl(icon: "plus", label: "添加附件") { store.importAttachment = true }.disabled(store.busy)
                Spacer()
                Button { if store.busy { store.stop() } else { store.send() } } label: {
                    ActionIcon(name: store.busy ? "stop.fill" : "arrow.up", size: store.busy ? 16 : 20).foregroundStyle(Theme.onAccent)
                        .frame(width: 44, height: 44).background(Theme.accent, in: Circle())
                }.buttonStyle(.plain).disabled(!store.busy && store.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && store.attachments.isEmpty)
                    .opacity(!store.busy && store.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && store.attachments.isEmpty ? 0.45 : 1)
                    .accessibilityLabel(store.busy ? "停止任务" : "发送任务")
            }
        }.padding(14).background(Theme.surface, in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.border, lineWidth: 1))
            .shadow(color: Theme.ink.opacity(0.025), radius: 8, y: 2).padding(.horizontal, 16).padding(.top, 8)
    }
    private var tabbar: some View {
        let tabs = [("bubble.left.and.bubble.right", "对话"), ("clock.arrow.circlepath", "动态"), ("lightbulb", "点子"), ("flag", "目标"), ("folder", "资源库")]
        return HStack(spacing: 3) {
            ForEach(0..<tabs.count, id: \.self) { index in
                Button { store.tab = index } label: {
                    ActionIcon(name: tabs[index].0, size: 22)
                        .frame(width: 48, height: 44)
                        .foregroundStyle(store.tab == index ? Theme.ink : Theme.secondary)
                        .background(store.tab == index ? Theme.selected : Color.clear, in: Capsule())
                        .frame(maxWidth: .infinity).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton).accessibilityLabel(tabs[index].1).accessibilityAddTraits(store.tab == index ? .isSelected : [])
            }
        }.padding(5).background(Theme.surface, in: Capsule()).overlay(Capsule().stroke(Theme.border, lineWidth: 1)).padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 6)
    }
 }

struct AttachmentsView: View { var body: some View { AttachmentDrawer() } }

struct ChatView: View {
    @EnvironmentObject private var store: AppStore
    var openComputer: () -> Void
    @State private var followLatest = true
    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if store.messages.isEmpty && store.pendingPrompt == nil { welcome }
                    ForEach(store.messages) { message in MessageView(message: message) }
                    if let pending = store.pendingPrompt { MessageView(message: ChatMessage(role: "user", text: pending, attachments: store.pendingAttachments)) }
                    if store.busy || !store.activities.isEmpty { execution }
                    ForEach(store.approvals) { approval in ApprovalCard(approval: approval) }
                    if let image = store.screenshot, !store.activities.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("电脑画面", systemImage: "desktopcomputer").font(.caption).foregroundStyle(Theme.secondary)
                            ScreenshotImage(data: image).clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                    }
                    if !store.busy, store.current?.status == "需要重连" {
                        Button { store.reconnect() } label: { Label("恢复连接，查看任务结果", systemImage: "arrow.clockwise") }.font(.subheadline).buttonStyle(.bordered)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }.padding(.horizontal, 20).padding(.vertical, 24)
            }.scrollDismissesKeyboard(.interactively)
                .simultaneousGesture(DragGesture().onChanged { _ in followLatest = false })
                .onChange(of: store.messages.last?.text) { _, _ in if followLatest { reader.scrollTo("bottom", anchor: .bottom) } }
                .onChange(of: store.pendingPrompt) { _, value in if value != nil { followLatest = true; reader.scrollTo("bottom", anchor: .bottom) } }
                .onChange(of: store.activeID) { _, _ in followLatest = true; reader.scrollTo("bottom", anchor: .bottom) }
                .onChange(of: store.approvals.count) { _, count in if count > 0 { followLatest = true; withAnimation { reader.scrollTo("bottom", anchor: .bottom) } } }
                .overlay(alignment: .bottomTrailing) {
                    if !followLatest && !store.messages.isEmpty {
                        Button { followLatest = true; withAnimation { reader.scrollTo("bottom", anchor: .bottom) } } label: {
                            Label("最新消息", systemImage: "arrow.down").font(.caption).padding(10).background(Theme.surface, in: Capsule()).overlay(Capsule().stroke(Theme.border))
                        }.buttonStyle(.plain).padding(16)
                    }
                }
        }
    }
    private var phase: String {
        if !store.approvals.isEmpty { return "等待你的确认" }
        if store.deploymentStatus.hasPrefix("正在") { return "正在准备运行环境" }
        if let activity = store.activities.last, activity.status == "running" { return activity.title }
        return store.busy ? "阿哈正在思考" : (store.current?.status ?? "已完成")
    }
    private var execution: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                if store.busy && store.approvals.isEmpty { ProgressView().controlSize(.small) }
                else { Image(systemName: store.approvals.isEmpty ? "checkmark.circle" : "hand.raised").foregroundStyle(Theme.accent) }
                Text(phase).font(.system(size: 13, weight: .medium)); Spacer()
            }
            if store.busy && store.deploymentStatus.hasPrefix("正在") { Text(store.deploymentStatus).font(.caption).foregroundStyle(Theme.secondary) }
            if !store.activities.isEmpty {
                DisclosureGroup("查看执行过程") {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(store.activities) { activity in
                            HStack {
                                Image(systemName: activity.status == "running" ? "circle.dotted" : activity.status == "error" ? "exclamationmark.circle" : "checkmark.circle")
                                Text(activity.title); Spacer()
                                Text(activity.status == "running" ? "进行中" : activity.status == "error" ? "失败" : "完成").foregroundStyle(Theme.secondary)
                            }.font(.caption)
                        }
                    }.padding(.top, 12)
                }.font(.caption).tint(Theme.secondary)
            }
        }.padding(14).background(Theme.chrome, in: RoundedRectangle(cornerRadius: 14))
    }
    private var welcome: some View {
        VStack(alignment: .leading, spacing: 28) {
            VStack(alignment: .leading, spacing: 12) {
                AhaMark(size: 56)
                Text("一个想法，\n从这里开始。").font(.system(size: 30, weight: .semibold)).tracking(-1).lineSpacing(3)
                Text("聊一聊，理清思路，或把事情交给阿哈。")
                    .font(.system(size: 15)).foregroundStyle(Theme.secondary).lineSpacing(5)
            }.padding(.top, 24)
            VStack(spacing: 10) {
                suggestion("text.alignleft", "整理一段内容", "粘贴文字，让阿哈提炼重点", "帮我整理下面这段内容，提炼重点：")
                suggestion("lightbulb", "一起想个办法", "从问题开始，找到下一步", "我有一个想法，想和你一起梳理。")
                suggestion("checkmark.square", "安排一件事", "拆成几个可执行的小步骤", "帮我把一个目标拆成清晰的行动步骤。")
            }
            if !store.config.isReady {
                Button { store.navigate(.settings) } label: { Label("连接你的模型与沙箱", systemImage: "arrow.up.right").font(.subheadline).foregroundStyle(Theme.accent) }.buttonStyle(.plain)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func suggestion(_ icon: String, _ title: String, _ detail: String, _ prompt: String) -> some View {
        Button { store.draft = prompt } label: {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 20, weight: .regular)).frame(width: 24)
                VStack(alignment: .leading, spacing: 4) { Text(title).font(.system(size: 15, weight: .medium)); Text(detail).font(.caption).foregroundStyle(Theme.secondary) }
                Spacer(); Image(systemName: "arrow.up.left").font(.caption).foregroundStyle(Theme.tertiary)
            }.padding(16).background(Theme.chrome, in: RoundedRectangle(cornerRadius: 14))
        }.buttonStyle(.plain)
    }
}
struct MessageView: View {
    var message: ChatMessage
    @State private var copied = false
    var body: some View {
        if message.role == "user" {
            VStack(alignment: .trailing, spacing: 8) {
                ForEach(message.attachments ?? []) { item in
                    if item.kind == "image" { MessagePhoto(attachment: item) }
                    else { AttachmentChip(attachment: item) }
                }
                if !message.text.isEmpty {
                    Text(message.text).font(.system(size: 16)).lineSpacing(5).textSelection(.enabled)
                        .padding(.horizontal, 16).padding(.vertical, 13)
                        .background(Theme.chrome, in: RoundedRectangle(cornerRadius: 18))
                }
            }
            .padding(.leading, 36)
            .frame(maxWidth: .infinity, alignment: .trailing)
        } else if !message.text.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 7) { AhaMark(size: 22); Text("阿哈").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.secondary) }
                AssistantMarkdown(text: message.text)
                HStack(spacing: 18) {
                    Button { copyText(message.text); copied = true } label: { Label(copied ? "已复制" : "复制", systemImage: copied ? "checkmark" : "doc.on.doc") }
                    ShareLink(item: message.text) { Label("分享", systemImage: "square.and.arrow.up") }
                }.font(.system(size: 11)).foregroundStyle(Theme.secondary).buttonStyle(.plain)
            }
        }
    }
}

#endif
import SwiftUI
struct ApprovalCard: View {
    @EnvironmentObject private var store: AppStore
    var approval: PendingApproval
    var body: some View {
        QuietCard {
            VStack(alignment: .leading, spacing: 12) {
                Label("需要你的确认", systemImage: "hand.raised").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.accent)
                Text(ToolActivity.title(for: approval.action)).font(.system(size: 13, weight: .medium))
                if !approval.detail.isEmpty { Text(approval.detail).font(.system(size: 13)).foregroundStyle(Theme.secondary).textSelection(.enabled) }
                Text(approval.device ? "仅执行本次操作。允许后，系统可能请求设备权限。" : "请核对操作内容，允许后将在你的云端环境执行。") .font(.caption).foregroundStyle(Theme.tertiary)
                HStack {
                    Button("拒绝") { store.answer(approval, allowed: false) }.buttonStyle(.bordered)
                    Spacer()
                    Button("允许这一次") { store.answer(approval, allowed: true) }.buttonStyle(.borderedProminent).tint(Theme.accent).foregroundStyle(Theme.onAccent)
                }.disabled(store.answeringApproval)
            }
        }
    }
}
