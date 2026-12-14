import Foundation
import CryptoKit
import SwiftUI

@MainActor final class AppStore: ObservableObject {
    @Published var config = AppConfig()
    @Published var conversations: [Conversation] = []
    @Published var activeID: UUID?
    @Published var busy = false
    @Published var backgroundJobs = 0
    @Published private(set) var backgroundProgress: String?
    @Published private var live: URLSessionWebSocketTask?
    private var unconfirmed: Set<String> = []
    private var mainRunning = false
    var activeWork: Bool { busy || live != nil || backgroundJobs > 0 }
    var canSend: Bool { !computerWorking && (!busy || live != nil) }
    var canStop: Bool { busy || backgroundJobs > 0 }
    @Published var connected = false
    @Published var error: String?
    @Published var connectorNotice: String?
    @Published var activities: [ToolActivity] = []
    @Published var approvals: [PendingApproval] = []
    @Published var screenshot: Data?
    @Published var navigationPath: [AppRoute] = []
    @Published var showingHistory = false
    @Published var importAttachment = false
    @Published var tab = 0
    @Published var immersive = false
    @Published var focusMessage: UUID?
    @Published var reply: ChatMessage?
    @Published var draft = ""
    @Published var attachments: [ContextAttachment] = []
    @Published var pendingAttachments: [ContextAttachment] = []
    @Published var answeringApproval = false
    @Published var pendingPrompt: String?
    @Published var desktopFrame: DesktopFrame?
    @Published private(set) var cloudState: CloudRuntime.DesktopState = .checking
    @Published private(set) var desktopPreview: Data?
    @Published private(set) var preparingCloud = false
    @Published var computerWorking = false
    @Published var computerError: String?
    @Published var computerStatus = "未启动"
    private var computerAPI: RuntimeAPI?
    private var computerSession: String?
    private var computerPolling = false
    private var computerStarting: Task<Void, Never>?
    @Published var deploymentStatus = "未连接"
    private let cloudRuntime = CloudRuntime()
    private var task: Task<Void, Never>?
    private var cursor = 0
    private var hadRunError = false
    private let phone = PhoneBridge()
    var current: Conversation? { conversations.first { $0.id == activeID } }
    var messages: [ChatMessage] { current?.messages ?? [] }
    var remoteID: String? { current?.remoteID }
    var canReconnect: Bool { !busy && current?.status=="需要重连" && remoteID != nil }
    init() {
        #if DEBUG && targetEnvironment(simulator)
        if let mode=ChatStorage.fixture {
            if ProcessInfo.processInfo.arguments.contains("-resetThymeUI"){try? FileManager.default.removeItem(at:ChatStorage.directory)}
            if let chats=try? ChatStorage.load(),!chats.isEmpty {conversations=chats;activeID=chats.first?.id}
            else{
                newConversation()
                if mode=="desk"{
                    let size=CGSize(width:960,height:600)
                    let format=UIGraphicsImageRendererFormat();format.scale=1
                    let bytes=UIGraphicsImageRenderer(size:size,format:format).pngData{ctx in
                        UIColor.secondarySystemBackground.setFill();ctx.fill(CGRect(origin:.zero,size:size))
                        UIColor.tertiarySystemFill.setFill()
                        for x in stride(from:0,to:960,by:60){ctx.fill(CGRect(x:x,y:0,width:1,height:600))}
                        for y in stride(from:0,to:600,by:60){ctx.fill(CGRect(x:0,y:y,width:960,height:1))}
                        ("本地布局测试 · 未连接云电脑" as NSString).draw(at:CGPoint(x:244,y:188),withAttributes:[.font:UIFont.systemFont(ofSize:36),.foregroundColor:UIColor.secondaryLabel])
                    }
                    desktopFrame=DesktopFrame(data:bytes.base64EncodedString(),width:960,height:600,idleExpiresAt:Date().addingTimeInterval(60).timeIntervalSince1970*1000,expiresAt:0)
                    computerStatus="本地测试"
                }else if mode=="markup"{
                    update { chat in
                        chat.messages = [ChatMessage(role: "assistant", text: """
                        **生长计划**
                        1. 选一个朝南的窗台，早上浇一点水，避免傍晚在叶片上积水。
                           - 春季：注意通风
                           - 夏季：避免暴晒
                        2. 查看光照记录

                        | 位置 | 每日光照时长 | 浇水频率 | 备注 |
                        | :--- | ---: | :---: | --- |
                        | 阳台 | 6 小时 | 每周两次 | 需要通风 |
                        | 书房窗边 | 3 小时 | 每周一次 | 每周转动花盆，让每一枝都有阳光 |

                        ```swift
                        func water() {
                            print("Hello thyme, remember to water the herbs every morning")
                        }
                        ```

                        | 周一 | 周二 | 周三 | 周四 | 周五 | 周六 | 周日 |
                        | --- | --- | --- | --- | --- | --- | --- |
                        | 播种 | 透气 | 浇水 | 发芽 | 通风 | 追肥 | 修枝 |

                        """)]
                    }
                }else if mode != "blank"{
                    let lines=["明天下午有空写点东西吗？","午饭后一直到六点都空着。","给你留两点到四点？","好呀，先留两小时","以后每周三下午都留给我写作吧","好，那周三就是写作日了。","帮我打开上次的提纲吧","打开啦，在云电脑上。"]
                    update {chat in
                        chat.title="周三写作"
                        chat.messages=lines.enumerated().map{i,s in ChatMessage(role:[0,3,4,6].contains(i) ? "user":"assistant",text:s,date:Date().addingTimeInterval(i<4 ? -20000:-60))}
                    }
                    if let item=try? AttachmentStorage.store(Data("模拟器测试文件".utf8),name:"周三写作提纲.md",kind:"document",text:"模拟器测试文件"){
                        var journal=Journal();journal.files=[item]
                        if mode != "chat",let chat=current{
                            let age=mode=="mature" ? [96,73,45,3]:mode=="branch" ? [51,28]:[37,14]
                            if mode=="branch"{journal.credited=Set((0..<13).map{_ in UUID()})}
                            journal.dates=age.map{Date().addingTimeInterval(Double(-86400*$0))}
                            let examples=[("写作","每周三下午留给自己写作。"),("音乐","写作时听古典音乐。"),("运动","周末喜欢慢跑。"),("口味","喝拿铁喜欢换成燕麦奶。"),("作息","晚上十一点后不安排工作。")]
                            journal.entries=examples.enumerated().map{i,e in Memory(id:i==0 ? chat.messages[4].id:UUID(),source:chat.id,topic:e.0,text:e.1,date:Date().addingTimeInterval(Double(-86400*i)),saved:i>=3)}
                        }
                        try? JSONEncoder().encode(journal).write(to:ChatStorage.directory.appendingPathComponent("garden.json"))
                    }
                }
            }
            if ProcessInfo.processInfo.arguments.contains("-replayStream") { Task { try? await self.replayStream() } }
            return
        }
        #endif
        do {
            config = try SecureStore.load() ?? AppConfig()
            if let cloud = config.cloud { config.configureCloud(cloud) }
        }
        catch { self.error = error.localizedDescription }
        do { conversations = try ChatStorage.load() }
        catch { self.error = error.localizedDescription }
        for index in conversations.indices where conversations[index].status == "回复中" {
            conversations[index].status = "已停止"
        }
        for index in conversations.indices where ["执行中", "后台执行中"].contains(conversations[index].status) {
            conversations[index].status = "需要重连"
        }
        activeID = conversations.sorted { $0.updatedAt > $1.updatedAt }.first?.id
        if activeID == nil { newConversation() }
    }
    private func persist() { do { try ChatStorage.save(conversations) } catch { self.error = "保存对话失败：\(error.localizedDescription)" } }
    private func update(_ body: (inout Conversation) -> Void) {
        guard let index = conversations.firstIndex(where: { $0.id == activeID }) else { return }
        body(&conversations[index]); conversations[index].updatedAt = Date(); persist()
    }
    func navigate(_ route: AppRoute) { if navigationPath.last != route { navigationPath.append(route) } }
    func openHistory() { guard !activeWork else { return }; showingHistory = true }
    func closeHistory() { showingHistory = false }
    func newConversation() {
        guard !activeWork else { return }
        closeHistory()
        for item in attachments { try? FileManager.default.removeItem(at: item.url) }
        task?.cancel(); let old = remoteID; let api = RuntimeAPI(config: config)
        if let old { Task { try? await api.close(id: old) } }
        let chat = Conversation(); conversations.insert(chat, at: 0); activeID = chat.id; navigationPath = []
        activities = []; approvals = []; screenshot = nil; cursor = 0; connected = false; attachments = []; reply = nil; draft = ""; error = nil; persist()
    }
    func select(_ id: UUID) {
        guard !activeWork else { return }
        closeHistory()
        if id != activeID {
            for item in attachments { try? FileManager.default.removeItem(at: item.url) }
            attachments = []; reply = nil; draft = ""
        }
        task?.cancel(); let old = remoteID; let api = RuntimeAPI(config: config)
        if let old { Task { try? await api.close(id: old) } }
        activeID = id; activities = []; approvals = []; screenshot = nil; cursor = 0; connected = false; error = nil; tab = 0; navigationPath = []
    }
    func save(_ next: AppConfig) throws {
        guard !activeWork else { throw APIError.message("请先停止当前任务再更改配置") }
        guard !computerWorking, desktopFrame == nil else { throw APIError.message("请先结束云电脑会话再更改配置") }
        if ChatStorage.fixture==nil {
            // Ephemeral addresses and tokens belong only to the separately tracked lease.
            var durable = next
            if durable.cloud != nil {
                durable.runtimeURL = AppConfig().runtimeURL
                durable.runtimeToken = ""
                durable.gatewayToken = ""
            }
            try SecureStore.save(durable)
        }
        let api = RuntimeAPI(config: config), old = remoteID
        if let old { Task { try? await api.close(id: old) } }
        if config.cloud != next.cloud {
            cloudState = .checking; desktopPreview = nil; computerStatus = "未启动"; computerError = nil
        }
        config = next; connected = false; activities = []; approvals = []; screenshot = nil
        // A changed model/connector set must create a fresh Pi session, not race an async close.
        for index in conversations.indices { conversations[index].remoteID = nil }
        persist()
    }
    private var answeringLocally = false

    private func quickReply(_ prompt: String, chatID: UUID) async throws -> Bool {
        answeringLocally = true
        defer { answeringLocally = false }
        let oldAPI = RuntimeAPI(config: config)
        var answer = ChatMessage(role: "assistant", text: "")
        do {
            let completed = try await LocalAgent(provider: config.agent.provider).answer(prompt, history: messages) { text in
                guard !Task.isCancelled, self.activeID == chatID else { return }
                if answer.text.isEmpty {
                    self.pendingPrompt = nil
                    self.connected = false
                    // The next Pi turn seeds a fresh journal with the local exchange.
                    // Do not contact a sleeping instance just to close a stale session.
                    if let previous = self.remoteID, self.config.cloud == nil || self.cloudRuntime.readyForChat(self.config.cloud) {
                        Task { try? await oldAPI.close(id: previous) }
                    }
                    answer.text = text
                    self.update { chat in
                        chat.remoteID = nil
                        if chat.messages.isEmpty { chat.title = String(prompt.prefix(24)) }
                        chat.messages.append(ChatMessage(role: "user", text: prompt))
                        chat.messages.append(answer)
                        chat.status = "回复中"
                    }
                    return
                }
                answer.text += text
                self.update { $0.messages[$0.messages.count - 1] = answer }
            }
            try Task.checkCancellation()
            guard completed else { return false }
            update { $0.status = "已完成" }
            return true
        } catch {
            if !answer.text.isEmpty {
                update { $0.status = Task.isCancelled ? "已停止" : "失败" }
                if !Task.isCancelled { self.error = "回复中断，已保留收到的内容。" }
                return true
            }
            throw error
        }
    }

    func ensureAgent() async throws -> RuntimeAPI {
        if ChatStorage.fixture != nil {throw APIError.message("本地界面测试已禁用联网")}
        guard config.hasModel else { throw APIError.message("请先配置百炼模型密钥。") }
        guard config.hasRuntime else { throw APIError.message("这项操作需要云沙箱，请先在设置中配置。") }
        preparingCloud = config.cloud != nil
        defer { preparingCloud = false }
        let api = try await cloudRuntime.prepare(config) { self.deploymentStatus = $0 }
        config = api.config
        if config.cloud != nil { cloudState = .running }
        return api
    }
    func deployAgent() {
        guard !activeWork else { return }
        busy = true; error = nil
        task = Task {
            do { _ = try await ensureAgent() }
            catch { if !Task.isCancelled { self.error = error.localizedDescription } }
            busy = false
        }
    }
    func releaseAgent() async {
        guard !activeWork else { return }
        busy = true
        defer { busy = false }
        do {
            try await cloudRuntime.release()
            cloudState = .absent; desktopPreview = nil; computerStatus = "未启动"
            connected = false; deploymentStatus = "已释放"
        } catch { self.error = "释放失败：\(error.localizedDescription)" }
    }
    // FC owns the idle timer even when iOS suspends the app. Only explicit activity
    // renews the lease. Never wake a paused instance from a timer or screen poll.
    private func renewLease() {
        guard let value = cloudRuntime.lease, value.ready, value.cloud == config.cloud else { return }
        Task {
            do { try await cloudRuntime.renew(value.id) }
            catch {
                if cloudRuntime.lease?.id == value.id && (live != nil || desktopFrame != nil) {
                    self.error = "云电脑连接不稳定，请检查网络。"
                }
            }
        }
    }
    func sceneChanged(_ phase: ScenePhase) {
        if phase == .background {
            if cloudRuntime.readyForChat(config.cloud) { renewLease() }
            if computerSession != nil || computerWorking { Task { await endComputer() } }
        }
        if phase == .active && canReconnect && config.hasRuntime { reconnect() }
    }
    func probeConnector(_ connector: MCPConfig) async throws -> MCPProbe {
        guard !activeWork else { throw APIError.message("请等待当前任务完成") }
        busy = true
        defer { busy = false }
        return try await ensureAgent().probe(connector)
    }
    func addAttachment(_ value: ContextAttachment) throws {
        guard attachments.count < 4, attachments.reduce(0, { $0 + $1.bytes }) + value.bytes <= 6_000_000 else {
            try? FileManager.default.removeItem(at: value.url)
            throw APIError.message("最多 4 个附件，处理后总大小不超过 6 MB")
        }
        attachments.append(value)
    }
    func removeAttachment(_ id: UUID) {
        if let item = attachments.first(where: { $0.id == id }) { try? FileManager.default.removeItem(at: item.url) }
        attachments.removeAll { $0.id == id }
    }
    static func contextText(_ text: String, attachments: [ContextAttachment]) -> String {
        ConversationSync.contextText(text, attachments: attachments)
    }
    private func receiveDeck(_ deck: DeckRef, turn: String) async throws {
        guard let id = remoteID, let chatID = activeID, deck.id.count == 64,
              deck.id.allSatisfy({ $0.isHexDigit }) else { throw APIError.message("演示文稿标识无效") }
        guard let row = messages.last(where: { $0.role == "assistant" && $0.turn == turn }) else { return }
        if let saved = row.attachments?.first(where: { $0.kind == "presentation" }),
           FileManager.default.fileExists(atPath: saved.url.path) { return }
        let bytes = try await RuntimeAPI(config: config).data("/v1/sessions/\(id)/decks/\(deck.id)")
        try Task.checkCancellation()
        guard chatID == activeID, id == remoteID else { throw CancellationError() }
        guard SHA256.hash(data: bytes).map({ String(format: "%02x", $0) }).joined() == deck.id else {
            throw APIError.message("演示文稿校验失败，请重新连接")
        }
        let file = try AttachmentStorage.store(bytes, name: deck.name, kind: "presentation", text: deck.outline)
        update { chat in
            if let i = chat.messages.firstIndex(where: { $0.id == row.id }) {
                chat.messages[i].attachments = [file]
            }
        }
    }
    private func synchronize(_ reply: SessionReply) async throws {
        cursor = reply.lastEventId; backgroundJobs = reply.background ?? 0
        #if os(macOS)
        approvals = reply.approvals
        #endif
        hadRunError = reply.error != nil
        if let message = reply.error { error = message }
        update { chat in
            chat.remoteID = reply.id
            chat.messages = ConversationSync.merge(local: chat.messages, remote: reply.history)
            chat.status = reply.busy ? "执行中" : (backgroundJobs > 0 ? "后台执行中" : (reply.cancelled == true ? "已停止" : (reply.error == nil ? "已同步" : "失败")))
        }
        #if os(iOS)
        for request in reply.approvals { try await handleTool(request, session: reply.id) }
        #endif
        for item in reply.history {
            guard let deck = item.deck, let turn = item.turn else { continue }
            do { try await receiveDeck(deck, turn: turn) }
            catch {
                update { $0.status = "需要重连" }
                throw error
            }
        }
    }
    func checkConnection(_ candidate: AppConfig) async throws -> String {
        let data = try await RuntimeAPI(config: candidate).data("/v1/connection")
        struct Connection: Decodable { var deployment: String }
        let connection = try JSONDecoder().decode(Connection.self, from: data)
        return "连接成功 · \(connection.deployment == "cloud-sandbox" ? "云端沙箱" : "本地调试")"
    }
    func send(_ text: String? = nil) {
        guard canSend else { return }
        guard config.hasModel else { navigate(.modelSettings); return }
        var prompt = (text ?? draft).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty || !attachments.isEmpty else { return }
        if prompt.isEmpty { prompt = "请查看这些附件，概括其中的内容。" }
        if let reply { prompt = "「" + String(reply.text.prefix(180)) + "」\n" + prompt }
        let pendingAttachment = attachments
        guard config.agent.provider.vision || !pendingAttachment.contains(where: { $0.kind == "image" }) else { error = "当前模型未启用图片输入，请在模型设置中选择支持图片的模型。"; return }
        let full = Self.contextText(prompt, attachments: pendingAttachment)
        guard full.count <= 24_000 else { error = "任务和附件合计不能超过 24000 字符"; return }
        guard ChatStorage.fixture == nil else { error = "本地界面测试已禁用联网"; return }
        if let live {
            do {
                let frame = try outgoing(prompt, pendingAttachment)
                draft = ""; attachments = []; reply = nil; error = nil
                Task {
                    do { try await live.send(frame) }
                    catch { live.cancel(with: .goingAway, reason: nil) }
                }
            } catch { self.error = error.localizedDescription }
            return
        }
        reply = nil; pendingPrompt = prompt; pendingAttachments = pendingAttachment
        draft = ""; attachments = []; error = nil; busy = true; hadRunError = false; activities = []; approvals = []; tab = 0
        let localID = activeID!
        task = Task {
            var submitted = false
            defer { pendingPrompt = nil; pendingAttachments = []; busy = false }
            do {
                // A live conversation took the fast path above. Never classify a reply
                // to an in-flight task, a reconnect or a message with attachments.
                if pendingAttachment.isEmpty && current?.status != "需要重连" {
                    let direct = try await SystemOne(provider: config.agent.provider)
                        .isSimple(prompt, history: messages, hasRuntime: config.hasRuntime)
                    try Task.checkCancellation()
                    if direct, try await quickReply(prompt, chatID: localID) { return }
                }
                try Task.checkCancellation()
                guard config.hasRuntime else {
                    navigate(.desktopSettings)
                    throw APIError.message("这项操作需要云电脑，请先配置沙箱密钥。")
                }
                let api = try await conversationAgent()
                try Task.checkCancellation()
                let reply = try await api.connect(id: remoteID, history: messages)
                try Task.checkCancellation()
                guard activeID == localID else { return }
                connected = true; try await synchronize(reply)
                mainRunning = reply.busy
                let socket = try api.live(id: reply.id, after: cursor)
                defer { finishLive(socket) }
                let frame = try outgoing(prompt, pendingAttachment)
                live = socket
                submitted = true; pendingPrompt = nil; pendingAttachments = []
                try await socket.send(frame)
                try await listen(socket)
            } catch {
                if !submitted { restoreDraft(prompt, attachments: pendingAttachment) }
                if !Task.isCancelled {
                    self.error = error.localizedDescription
                    connected = false
                    if submitted { update { $0.status = "需要重连" } }
                }
            }
            busy = false
        }
    }
    private func outgoing(_ text: String, _ files: [ContextAttachment]) throws -> URLSessionWebSocketTask.Message {
        let id = UUID().uuidString
        let frame = try RuntimeAPI.frame(requestID: id, text: Self.contextText(text, attachments: files), attachments: files)
        unconfirmed.insert(id)
        busy = true
        update { chat in
            if chat.messages.isEmpty { chat.title = String(text.prefix(24)) }
            chat.messages.append(ChatMessage(turn: id, role: "user", text: text, attachments: files))
            chat.status = "执行中"
        }
        return frame
    }
    private func finishLive(_ socket: URLSessionWebSocketTask) {
        socket.cancel(with: .normalClosure, reason: nil)
        if socket === live { live = nil; backgroundJobs = 0; backgroundProgress = nil; mainRunning = false; unconfirmed.removeAll() }
    }
    private func listen(_ socket: URLSessionWebSocketTask) async throws {
        let heartbeat = Task {
            guard config.cloud != nil else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(240)) } catch { return }
                guard live === socket else { return }
                renewLease()
            }
        }
        defer {
            heartbeat.cancel()
            if live === socket { renewLease() }
        }
        while !Task.isCancelled {
            let data: Data
            switch try await socket.receive() {
            case .string(let text): data = Data(text.utf8)
            case .data(let bytes): data = bytes
            @unknown default: continue
            }
            guard socket === live else { return }
            let event = try JSONDecoder().decode(RuntimeEvent.self, from: data)
            if let id = event.id {
                guard id > cursor else { continue }
                cursor = id
            }
            #if os(iOS)
            if event.type == "approval", let request = event.approval, let id = remoteID {
                try await handleTool(request, session: id)
                continue
            }
            #endif
            if receive(event) { return }
            if let deck = event.deck, let turn = event.turn { try await receiveDeck(deck, turn: turn) }
        }
    }
    private func restoreDraft(_ prompt: String, attachments items: [ContextAttachment]) {
        draft = draft.isEmpty ? prompt : prompt + "\n\n" + draft
        attachments = items
    }
    private func receive(_ event: RuntimeEvent) -> Bool {
        switch event.type {
        case "accepted", "rejected":
            if let id = event.requestId { unconfirmed.remove(id) }
            busy = mainRunning || !unconfirmed.isEmpty
            if event.type == "rejected" {
                error = event.message ?? "消息未送达"
                if let id = event.requestId, let message = messages.first(where: { $0.turn == id }) {
                    restoreDraft(message.text, attachments: message.attachments ?? [])
                    update { $0.messages.removeAll { $0.turn == id } }
                }
                if !mainRunning && backgroundJobs == 0 && unconfirmed.isEmpty { return true }
            }
        case "main":
            mainRunning = event.busy == true
            busy = mainRunning || !unconfirmed.isEmpty
            update { $0.status = busy ? "执行中" : (backgroundJobs > 0 ? "后台执行中" : "已完成") }
        case "progress": backgroundProgress = event.text
        case "background":
            if (event.count ?? 0) < backgroundJobs { backgroundProgress = nil }
            backgroundJobs = event.count ?? 0
        case "delta": update { chat in
            if let index = chat.messages.lastIndex(where: { $0.role == "assistant" && $0.turn == event.turn }) {
                chat.messages[index].text += event.text ?? ""
            } else {
                chat.messages.append(ChatMessage(turn: event.turn, role: "assistant", text: event.text ?? ""))
            }
        }
        case "tool":
            if let id = event.callId {
                if let index = activities.firstIndex(where: { $0.id == id }) { activities[index].status = event.status ?? "running" }
                else { activities.append(ToolActivity(id: id, name: event.name ?? "工具", status: event.status ?? "running")) }
            }
        #if os(macOS)
        case "approval": if let a = event.approval, !approvals.contains(where: { $0.id == a.id }) { approvals.append(a) }
        case "approval_resolved": approvals.removeAll { $0.id == event.approvalId }
        #endif
        case "screenshot": screenshot = event.data.flatMap { Data(base64Encoded: $0) }
        case "error": error = event.message ?? "执行失败"; hadRunError = true
        case "complete":
            guard unconfirmed.isEmpty else { return false }
            approvals = []; update { $0.status = event.cancelled == true ? "已停止" : (hadRunError ? "失败" : "已完成") }; return true
        default: break
        }
        return false
    }
    // Keep manual input across tabs until Pi actually needs the shared desktop.
    private func conversationAgent() async throws -> RuntimeAPI {
        if computerSession != nil {
            await endComputer()
            try Task.checkCancellation()
            guard computerSession == nil else { throw APIError.message("请先断开手动控制再重试") }
        }
        return try await ensureAgent()
    }
    func reconnect() {
        guard !activeWork, !computerWorking, let id = remoteID else { return }; busy = true; error = nil
        task = Task {
            defer { busy = false }
            do {
                let api = try await conversationAgent()
                let reply = try await api.connect(id: id, history: messages)
                connected = true; try await synchronize(reply)
                if reply.busy || backgroundJobs > 0 {
                    let socket = try api.live(id: reply.id, after: cursor)
                    live = socket; busy = reply.busy; mainRunning = reply.busy
                    defer { finishLive(socket) }
                    try await listen(socket)
                }
            } catch { self.error = error.localizedDescription; connected = false; update { $0.status = "需要重连" } }
            busy = false
        }
    }
    func stop() {
        if pendingPrompt != nil || answeringLocally || cloudRuntime.deploying {
            task?.cancel()
            return
        }
        guard let id = remoteID else { task?.cancel(); busy = false; return }
        Task {
            do {
                try await RuntimeAPI(config: config).stop(id: id)
                if live == nil && busy { task?.cancel(); busy = false; approvals = []; update { $0.status = "已停止" } }
            }
            catch { self.error = error.localizedDescription }
        }
    }
    #if os(iOS)
    // Older sandboxes also send approval events for desktop and connector tools.
    private func handleTool(_ request: PendingApproval, session: String) async throws {
        try Task.checkCancellation()
        guard session == remoteID, UUID(uuidString: request.id) != nil else { return }
        let api = RuntimeAPI(config: config)
        let result: String
        do {
            if request.device {
                let capabilities = ["phone_calendar": "calendar", "phone_reminder": "reminders",
                                    "phone_open_url": "browser", "phone_shortcut": "shortcuts"]
                guard let capability = capabilities[request.action], config.agent.phone.contains(capability) else {
                    throw APIError.message("尚未启用该手机能力")
                }
                // A reconnect may replay a request whose result was lost after an iOS write.
                let key = "thyme.executedDeviceRequests"
                let recent = UserDefaults.standard.stringArray(forKey: key) ?? []
                guard !recent.contains(request.id) else { throw APIError.message("设备请求已处理，不重复执行") }
                UserDefaults.standard.set(Array(recent.suffix(63)) + [request.id], forKey: key)
                result = try await phone.execute(request)
            } else {
                guard (config.hasDesktop && (request.action.hasPrefix("browser.") || request.action.hasPrefix("computer.")))
                    || config.agent.connectors.contains(where: { request.action.hasPrefix($0.name + ".") })
                else { throw APIError.message("尚未启用该工具") }
                result = "已授权"
            }
        } catch {
            self.error = error.localizedDescription
            try await api.answer(session: session, approval: request.id, allowed: false, result: "设备操作未完成，请勿自动重试")
            return
        }
        try await api.answer(session: session, approval: request.id, allowed: true, result: result)
    }
    #else
    func answer(_ approval: PendingApproval, allowed: Bool) {
        guard !answeringApproval, let id = remoteID else { return }; answeringApproval = true
        let api = RuntimeAPI(config: config)
        Task {
            defer { answeringApproval = false }
            do {
                let result = allowed && approval.device ? try await phone.execute(approval) : "用户已确认"
                try await api.answer(session: id, approval: approval.id, allowed: allowed, result: result)
                approvals.removeAll { $0.id == approval.id }
            } catch {
                self.error = error.localizedDescription
                // Never retry an iOS write after a network failure: its outcome may already have committed.
                try? await api.answer(session: id, approval: approval.id, allowed: false, result: "设备操作或结果回传失败；结果未知，不应重试。")
                approvals.removeAll { $0.id == approval.id }
            }
        }
    }
    #endif
    func watchComputer() async {
        if desktopFrame != nil {
            while !Task.isCancelled && desktopFrame != nil {
                await refreshComputer()
                do { try await Task.sleep(for: .seconds(4)) } catch { return }
            }
            return
        }
        guard config.cloud != nil, ChatStorage.fixture == nil, !computerWorking, !preparingCloud else { return }
        while !Task.isCancelled {
            do {
                let (state, api) = try await cloudRuntime.inspectDesktop(config)
                try Task.checkCancellation()
                guard !preparingCloud, !computerWorking, desktopFrame == nil else { return }
                cloudState = state
                guard let api else { desktopPreview = nil; return }
                // Older deployed agents lack preview. FC still knows the machine is running.
                let image = try? await api.data("/v1/desktop/preview")
                try Task.checkCancellation()
                desktopPreview = image ?? screenshot
            } catch {
                if !Task.isCancelled { cloudState = .unavailable; desktopPreview = nil }
                return
            }
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
        }
    }
    func startComputer() {
        guard !activeWork, !computerWorking, desktopFrame == nil else { return }
        guard config.hasDesktop, config.hasModel else { navigate(.desktopSettings); return }
        computerWorking = true; computerError = nil; computerStatus = "正在准备云电脑"
        computerStarting = Task {
            defer { computerWorking = false }
            do {
                if computerSession != nil {
                    await cleanComputer()
                    guard computerSession == nil else { throw APIError.message("请先重试结束上一次电脑会话") }
                }
                let api = try await ensureAgent()
                try Task.checkCancellation()
                computerStatus = "正在启动桌面"
                let session = try await api.connect(id: nil)
                computerAPI = api; computerSession = session.id
                let data = try await api.data("/v1/sessions/\(session.id)/desktop/open", method: "POST", object: [:])
                try Task.checkCancellation()
                applyDesktop(try JSONDecoder().decode(DesktopFrame.self, from: data))
                renewLease()
            } catch {
                if !Task.isCancelled { computerError = error.localizedDescription }
                await Task { await self.cleanComputer() }.value; computerStatus = "未连接"
            }
        }
    }
    private func applyDesktop(_ frame: DesktopFrame) {
        desktopFrame = frame; screenshot = Data(base64Encoded: frame.data); computerStatus = "已连接"
    }
    func refreshComputer() async {
        guard !computerWorking, !computerPolling, desktopFrame != nil, let api = computerAPI, let id = computerSession else { return }
        // An expired shared desktop can already be asleep. Do not poll or close
        // it through the data plane. Its manual lock expires independently.
        if config.cloud != nil, let frame = desktopFrame, frame.idleDeadline <= Date() {
            desktopFrame = nil; computerSession = nil; computerAPI = nil
            computerStatus = "已断开"
            return
        }
        computerPolling = true; defer { computerPolling = false }
        do {
            let data = try await api.data("/v1/sessions/\(id)/desktop/frame")
            guard computerSession == id else { return }
            applyDesktop(try JSONDecoder().decode(DesktopFrame.self, from: data))
        } catch {
            if Task.isCancelled || computerSession != id { return }
            let expired = desktopFrame.map { $0.idleDeadline <= Date() } ?? false
            computerError = expired ? nil : "画面连接已中断，请重新连接。"
            // Clearing the frame cancels the view's polling task; cleanup must outlive it.
            await Task { await self.cleanComputer() }.value
            computerStatus = computerSession == nil ? "已断开" : "待断开"
        }
    }
    func computerAction(_ action: String, text: String? = nil, x: Int? = nil, y: Int? = nil, direction: String? = nil) async {
        guard !busy, !computerWorking, desktopFrame != nil, let api = computerAPI, let id = computerSession else { return }
        computerWorking = true; computerError = nil
        defer { computerWorking = false }
        while computerPolling { do { try await Task.sleep(nanoseconds: 50_000_000) } catch { return } }
        guard computerSession == id, desktopFrame != nil else { return }
        var body: [String: Any] = ["action": action]
        if let text { body["text"] = text }; if let x { body["x"] = x }; if let y { body["y"] = y }; if let direction { body["direction"] = direction }
        do {
            let data = try await api.data("/v1/sessions/\(id)/desktop/action", method: "POST", object: body)
            guard computerSession == id else { return }
            applyDesktop(try JSONDecoder().decode(DesktopFrame.self, from: data))
            renewLease()
        } catch { computerError = "操作未确认完成，请先刷新画面，避免重复执行。\n\(error.localizedDescription)" }
    }
    private func cleanComputer() async {
        let api = computerAPI, id = computerSession
        if config.cloud != nil, let frame = desktopFrame {
            desktopPreview = Data(base64Encoded: frame.data)
            if frame.idleDeadline <= Date() {
                desktopFrame = nil; computerSession = nil; computerAPI = nil
                return
            }
        }
        desktopFrame = nil
        if let api, let id {
            do {
                try await api.close(id: id)
                if computerSession == id { computerAPI = nil; computerSession = nil }
            }
            catch { computerError = "断开失败，请重试。" }
        }
    }
    func endComputer() async {
        computerStarting?.cancel()
        if let starting = computerStarting { await starting.value; computerStarting = nil }
        await cleanComputer(); computerStatus = computerSession == nil ? "已断开" : "待断开"
    }
    func deleteMessage(_ id:UUID) {
        guard !activeWork else { return }
        if let remoteID { let api=RuntimeAPI(config:config); Task {try? await api.close(id:remoteID)} }
        update { chat in
            chat.messages.removeAll{$0.id==id}
            chat.remoteID=nil
            chat.title=chat.messages.first(where:{$0.role=="user"}).map{String($0.text.prefix(24))} ?? "新对话"
            chat.status="已保存"
        }
        if reply?.id==id {reply=nil}
    }
    func reuse(_ item:ContextAttachment) throws {
        let data=try Data(contentsOf:item.url)
        try addAttachment(AttachmentStorage.store(data,name:item.name,kind:item.kind,text:item.text))
    }
    func retryDraft() {
        guard let message=messages.last(where:{$0.role=="user"}) else{return}
        if draft.isEmpty {draft=message.text}
        if attachments.isEmpty {
            do {for a in message.attachments ?? [] {try reuse(a)}} catch {self.error=error.localizedDescription}
        }
    }
    func deleteConversation(_ id: UUID) {
        guard !activeWork else { return }
        let chat = conversations.first { $0.id == id }
        if let remote = chat?.remoteID { let api = RuntimeAPI(config: config); Task { try? await api.close(id: remote) } }
        conversations.removeAll { $0.id == id }
        if activeID == id { activeID = nil; newConversation() }
        persist()
    }
}
