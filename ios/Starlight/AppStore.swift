import Foundation
import CryptoKit
import SwiftUI

// One cursor in desktop pixels. Apply local motion immediately, then replay
// only unacknowledged input on top of each authoritative X11 coordinate.
@MainActor final class DesktopCursor: ObservableObject {
    @Published private(set) var point: CGPoint?
    private(set) var confirmed: CGPoint?
    func reset() {
        point = nil
        confirmed = nil
    }
    private func offset(_ p: CGPoint, _ delta: CGPoint) -> CGPoint {
        CGPoint(x: min(1279, max(0, p.x + delta.x)), y: min(799, max(0, p.y + delta.y)))
    }
    func advance(_ delta: CGPoint) {
        if let point { self.point = offset(point, delta) }
    }
    func confirm(_ origin: CGPoint, pending: [CGPoint], unsent: CGPoint) {
        confirmed = origin
        let next = offset(pending.reduce(origin, offset), unsent)
        if point != next { point = next }
    }
}

@MainActor protocol ConversationMemory: AnyObject {
    func recall(_ query: String) -> [String]
    func consider(_ message: ChatMessage, source: UUID, store: AppStore)
    func command(_ message: ChatMessage, source: UUID) -> String?
}

@MainActor final class AppStore: ObservableObject {
    weak var memory: (any ConversationMemory)?
    @Published var config = AppConfig()
    @Published var conversations: [Conversation] = []
    @Published var activeID: UUID?
    var busy: Bool { get { run.busy } set { run.busy = newValue } }
    var backgroundJobs: Int { get { run.backgroundJobs } set { run.backgroundJobs = newValue } }
    var backgroundProgress: String? { get { run.backgroundProgress } set { run.backgroundProgress = newValue } }
    private var runs: [UUID: ChatRun] = [:]
    private let initialID = UUID()
    private var run: ChatRun {
        let id = activeID ?? initialID
        if let existing = runs[id] { return existing }
        let next = ChatRun(id: id, store: self)
        runs[id] = next
        return next
    }
    func working(_ id: UUID) -> Bool { runs[id]?.activeWork == true }
    var activeWork: Bool { runs.values.contains { $0.activeWork } }
    var currentWork: Bool { run.activeWork }
    var canSend: Bool { run.canSend }
    func stop(in id: UUID) { runs[id]?.stop() }
    func send(_ text: String? = nil) { run.send(text) }
    func stop() { run.stop() }
    func reconnect() { run.reconnect() }
    #if os(macOS)
    func answer(_ approval: PendingApproval, allowed: Bool) { run.answer(approval, allowed: allowed) }
    #endif
    var connected: Bool { get { run.connected } set { run.connected = newValue } }
    var error: String? { get { run.error } set { run.error = newValue } }
    @Published var connectorNotice: String?
    var activities: [ToolActivity] { get { run.activities } set { run.activities = newValue } }
    var approvals: [PendingApproval] { get { run.approvals } set { run.approvals = newValue } }
    var screenshot: Data? { get { run.screenshot } set { run.screenshot = newValue } }
    @Published var navigationPath: [AppRoute] = []
    @Published var showingHistory = false
    @Published var importAttachment = false
    @Published var tab = 0
    @Published var immersive = false
    @Published var focusMessage: UUID?
    var reply: ChatMessage? { get { run.reply } set { run.reply = newValue } }
    var draft: String { get { run.draft } set { run.draft = newValue } }
    var attachments: [ContextAttachment] { get { run.attachments } set { run.attachments = newValue } }
    var pendingAttachments: [ContextAttachment] { get { run.pendingAttachments } set { run.pendingAttachments = newValue } }
    var answeringApproval: Bool { get { run.answeringApproval } set { run.answeringApproval = newValue } }
    var pendingPrompt: String? { get { run.pendingPrompt } set { run.pendingPrompt = newValue } }
    @Published var desktopFrame: DesktopFrame?
    @Published private(set) var cloudState: CloudRuntime.DesktopState = .checking
    var sharedScreen: Bool { config.cloud != nil && desktopFrame != nil }
    // Last frame is only a preview until the new socket delivers its first frame.
    @Published private(set) var desktopPreview: DesktopFrame?
    private var inputRevision = 0
    @Published private(set) var preparingCloud = false
    @Published var computerWorking = false
    @Published var computerError: String?
    @Published var computerStatus = "未启动"
    private var computerAPI: RuntimeAPI?
    private var computerSession: String?
    private var computerPolling = false
    private var computerStarting: Task<Void, Never>?
    @Published var deploymentStatus = "未连接"
    fileprivate let cloudRuntime = CloudRuntime()
    fileprivate let phone = PhoneBridge()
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
                if mode=="blank", ProcessInfo.processInfo.arguments.contains("-savedMemory"), let chat = current {
                    var journal = Journal()
                    journal.entries = [Memory(id: UUID(), source: chat.id, topic: "咖啡", text: "拿铁换燕麦奶。",
                        saved: true, automatic: true, keywords: ["拿铁", "咖啡"])]
                    try? JSONEncoder().encode(journal).write(to: ChatStorage.directory.appendingPathComponent("garden.json"))
                }else if mode=="desk"{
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
                    if ProcessInfo.processInfo.arguments.contains("-connectingDesktop") {
                        config.configureCloud(CloudSandboxConfig(apiKey: "fixture"))
                        preparingCloud = true
                        desktopFrame = nil
                    }
                    if ProcessInfo.processInfo.arguments.contains("-sharedBusy") {
                        config.configureCloud(CloudSandboxConfig(apiKey: "fixture"))
                        cloudState = .running
                        busy = true; backgroundJobs = 1
                    }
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
            if ProcessInfo.processInfo.arguments.contains("-largeHistory") {
                for (title, count) in [("长对话", 72), ("短对话", 14), ("新侧聊", 6)] {
                    var chat = Conversation(title: title)
                    for i in 1..<count {
                        let answer = "## 养护记录 \(i)\n" + String(repeating: "这周放到窗边，每天浇水。", count: i % 28)
                            + "\n\n| 植物 | 位置 |\n|---|---|\n| 百里香 | 阳台 |"
                        chat.messages.append(ChatMessage(role: i % 2 == 0 ? "assistant" : "user", text: i % 2 == 0 ? answer : "记录一下"))
                    }
                    chat.messages.append(ChatMessage(role: "assistant", text: title + "结束"))
                    conversations.append(chat)
                }
            }
            if ProcessInfo.processInfo.arguments.contains("-backgroundOnly") {
                backgroundJobs = 1
                backgroundProgress = "正在执行后台任务"
            }
            if ProcessInfo.processInfo.arguments.contains("-composerTest") { config.agent.provider = .bailian(key: "sk-fixture", model: "") }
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
    private func update(_ body: (inout Conversation) -> Void) { update(activeID, body) }
    fileprivate func update(_ activeID: UUID?, _ body: (inout Conversation) -> Void) {
        guard let index = conversations.firstIndex(where: { $0.id == activeID }) else { return }
        body(&conversations[index]); conversations[index].updatedAt = Date(); persist()
    }
    func navigate(_ route: AppRoute) { if navigationPath.last != route { navigationPath.append(route) } }
    func openHistory() { showingHistory = true }
    func closeHistory() { showingHistory = false }
    func newConversation() {
        let chat = Conversation()
        conversations.insert(chat, at: 0)
        select(chat.id)
        persist()
    }
    func select(_ id: UUID) {
        closeHistory()
        activeID = id
        tab = 0
        navigationPath = []
        if canReconnect && config.hasRuntime { reconnect() }
    }
    func save(_ next: AppConfig) throws {
        guard !activeWork else { throw APIError.message("请先停止当前任务再更改配置") }
        guard !computerWorking, desktopFrame == nil || sharedScreen else { throw APIError.message("请先结束云电脑会话再更改配置") }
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
        let api = RuntimeAPI(config: config)
        for (id, session) in runs where session.connected {
            if let old = conversations.first(where: { $0.id == id })?.remoteID {
                Task { try? await api.close(id: old) }
            }
        }
        for session in runs.values { session.connected = false; session.activities = []; session.screenshot = nil }
        let keepDisplay = config.cloud != nil && config.cloud == next.cloud && sharedScreen
        invalidateConnection(keepDisplay: keepDisplay)
        if config.cloud != next.cloud {
            clearSharedScreen(.checking); computerStatus = "未启动"; computerError = nil
        }
        config = next; connected = false; activities = []; approvals = []; screenshot = nil
        // A changed model/connector set must create a fresh Pi session, not race an async close.
        for index in conversations.indices { conversations[index].remoteID = nil }
        if foreground { warm() }
        persist()
    }
    private var preparing: Task<RuntimeAPI, Error>?
    private var ready: RuntimeAPI?
    private var generation = 0
    private var foreground = false
    private var maintenance: Task<Void, Never>?
    private func invalidateConnection(keepDisplay: Bool = false) {
        generation += 1
        preparing?.cancel()
        preparing = nil
        ready = nil
        maintenance?.cancel()
        preparingCloud = false
        if !keepDisplay { stopDisplay() }
    }
    func ensureAgent() async throws -> RuntimeAPI {
        guard ChatStorage.fixture == nil else { throw APIError.message("本地界面测试已禁用联网") }
        guard config.hasRuntime else { throw APIError.message("请先配置云电脑。") }
        guard config.cloud != nil else { return RuntimeAPI(config: config) }
        if let ready, cloudRuntime.readyForChat(config.cloud) { return ready }
        if let preparing { return try await preparing.value }
        let snapshot = config, epoch = generation
        preparingCloud = true
        let job = Task<RuntimeAPI, Error> {
            try Task.checkCancellation()
            defer { if epoch == generation { preparing = nil; preparingCloud = false } }
            let started = Date()
            do {
                let api = try await cloudRuntime.prepare(snapshot) { status in
                    guard epoch == self.generation else { return }
                    self.deploymentStatus = status
                    DeviceLog.shared.add(status)
                }
                try Task.checkCancellation()
                guard epoch == generation else { throw CancellationError() }
                ready = api
                config = api.config
                cloudState = .running
                computerError = nil
                DeviceLog.shared.elapsed("云电脑 · 就绪", started)
                return api
            } catch {
                if epoch == generation {
                    ready = nil
                    cloudState = .unavailable
                    computerError = error.localizedDescription
                    DeviceLog.shared.failure("云电脑 · 初始化", error)
                }
                throw error
            }
        }
        preparing = job
        return try await job.value
    }
    // App lifetime owns one authenticated socket. A hidden tab retains the first
    // frame and suspends subsequent captures without dropping the input connection.
    private var desktopVisible = false
    private var displayFailures = 0
    private var displayTask: Task<Void, Never>?
    private func warm() {
        maintenance?.cancel()
        guard foreground, config.cloud != nil, ChatStorage.fixture == nil else { return }
        maintenance = Task {
            var delay = 3
            while !Task.isCancelled {
                do {
                    let api = try await ensureAgent()
                    try Task.checkCancellation()
                    if displayTask == nil {
                        displayTask = Task {
                            do { try await streamDesktop(api) }
                            catch {
                                guard !Task.isCancelled else { return }
                                clearSharedScreen(.checking, retainPreview: true)
                                computerError = nil
                                DeviceLog.shared.failure("桌面 · 连接", error)
                                ready = nil
                                displayFailures = min(displayFailures + 1, 5)
                                do { try await Task.sleep(for: .seconds(1 << displayFailures)) } catch { return }
                                displayTask = nil
                                warm()
                            }
                        }
                    }
                    delay = 3
                    try await Task.sleep(for: .seconds(240))
                    if let lease = cloudRuntime.lease { try await cloudRuntime.renew(lease.id) }
                } catch {
                    if Task.isCancelled { return }
                    ready = nil
                    DeviceLog.shared.failure("云电脑 · 预热或续期", error)
                    try? await Task.sleep(for: .seconds(delay))
                    delay = min(90, delay * 2)
                }
            }
        }
    }
    private func stopDisplay() {
        displayTask?.cancel()
        displayTask = nil
        disconnectDisplay()
    }
    func deployAgent() {
        Task { do { _ = try await ensureAgent() } catch { self.error = error.localizedDescription } }
    }
    func releaseAgent() async {
        guard !activeWork, !preparingCloud else { return }
        invalidateConnection()
        do {
            try await cloudRuntime.release()
            clearSharedScreen(.absent); computerStatus = "未启动"
            connected = false; deploymentStatus = "已释放"
        } catch { self.error = "释放失败：\(error.localizedDescription)" }
    }
    fileprivate func renewLease() {
        guard let value = cloudRuntime.lease, value.ready, value.cloud == config.cloud else { return }
        Task {
            do { try await cloudRuntime.renew(value.id) }
            catch { DeviceLog.shared.failure("云电脑 · 续期", error) }
        }
    }
    func sceneChanged(_ phase: ScenePhase) {
        if phase == .background {
            foreground = false
            maintenance?.cancel()
            stopDisplay()
            ready = nil
            if config.cloud != nil { clearSharedScreen(.checking, retainPreview: true) }
            else if computerSession != nil || computerWorking { Task { await endComputer() } }
        } else if phase == .active && !foreground {
            foreground = true
            warm()
            if canReconnect && config.hasRuntime { reconnect() }
        }
    }
    func probeConnector(_ connector: MCPConfig) async throws -> MCPProbe {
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
    func checkConnection(_ candidate: AppConfig) async throws -> String {
        let data = try await RuntimeAPI(config: candidate).data("/v1/connection")
        struct Connection: Decodable { var deployment: String }
        let connection = try JSONDecoder().decode(Connection.self, from: data)
        return "连接成功 · \(connection.deployment == "cloud-sandbox" ? "云端沙箱" : "本地调试")"
    }
    private func clearSharedScreen(_ state: CloudRuntime.DesktopState, retainPreview: Bool = false) {
        desktopPreview = retainPreview ? (desktopFrame ?? desktopPreview) : nil
        disconnectDisplay()
        inputRevision += 1
        desktopFrame = nil
        computerAPI = nil
        cloudState = state
    }

    func watchComputer() async {
        guard config.cloud != nil else {
            while !Task.isCancelled && desktopFrame != nil {
                await refreshComputer()
                do { try await Task.sleep(for: .seconds(4)) } catch { return }
            }
            return
        }
        if ChatStorage.fixture != nil {
            if desktopFrame == nil { cloudState = .absent }
            return
        }
        setDesktopVisible(true)
    }
    func setDesktopVisible(_ visible: Bool) {
        if desktopVisible != visible && desktopFrame != nil {
            DeviceLog.shared.add(visible ? "桌面 · 恢复画面推送" : "桌面 · 暂停画面推送")
        }
        desktopVisible = visible
        if !visible { flushMovement(); measuredMovement = false; firstMove = nil }
        guard let display, desktopFrame != nil else { return }
        display.send(.string(visible ? "resume" : "pause")) { [weak display] error in
            if error != nil { display?.cancel(with: .goingAway, reason: nil) }
        }
    }
    private var display: URLSessionWebSocketTask?
    private var movement = (x: 0, y: 0)
    private var batching: Task<Void, Never>?
    let desktopCursor = DesktopCursor()
    private struct PendingInput {
        let delta: CGPoint
        let reply: CheckedContinuation<Bool, Never>?
    }
    private var acknowledgements: [PendingInput] = []
    private struct Position: Decodable { let x: Int; let y: Int; let ack: Bool? }
    private func reconcile(_ position: Position) {
        let origin = CGPoint(x: position.x, y: position.y)
        desktopCursor.confirm(origin, pending: acknowledgements.map(\.delta),
                              unsent: CGPoint(x: movement.x, y: movement.y))
    }
    private var firstMove: Date?
    private func disconnectDisplay() {
        display?.cancel(with: .goingAway, reason: nil)
        display = nil
        batching?.cancel()
        batching = nil
        movement = (0, 0)
        firstMove = nil
        measuredMovement = false
        desktopCursor.reset()
        for pending in acknowledgements { pending.reply?.resume(returning: false) }
        acknowledgements.removeAll()
    }
    private func streamDesktop(_ api: RuntimeAPI) async throws {
        try Task.checkCancellation()
        disconnectDisplay()
        let started = Date()
        let socket = try api.desktopLive()
        display = socket
        computerAPI = api
        var received = false
        var pendingPing = false
        let ping = Task {
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(10))
                    guard received, !pendingPing else { throw URLError(.timedOut) }
                    pendingPing = true
                    socket.sendPing { error in
                        Task { @MainActor in
                            pendingPing = false
                            if error != nil { socket.cancel(with: .goingAway, reason: nil) }
                        }
                    }
                } catch {
                    if !Task.isCancelled { socket.cancel(with: .goingAway, reason: nil) }
                    return
                }
            }
        }
        defer {
            ping.cancel()
            if display === socket { disconnectDisplay() }
        }
        try await withTaskCancellationHandler {
            while !Task.isCancelled {
                let message = try await socket.receive()
                guard display === socket else { throw CancellationError() }
                switch message {
                case .data(let bytes):
                    if desktopCursor.point == nil, let start = firstMove {
                        firstMove = nil
                        DeviceLog.shared.elapsed("桌面 · 首次移动后收到画面", start)
                    }
                    let first = !received
                    if first {
                        DeviceLog.shared.elapsed("桌面 · 首帧", started)
                        displayFailures = 0
                        received = true
                        computerError = nil
                    }
                    applyDesktop(DesktopFrame(data: bytes.base64EncodedString(), width: 1280, height: 800, idleExpiresAt: 0, expiresAt: 0))
                    if first && !desktopVisible { setDesktopVisible(false) }
                case .string(let status):
                    let position = try? JSONDecoder().decode(Position.self, from: Data(status.utf8))
                    if let position, position.ack != true {
                        reconcile(position)
                        continue
                    }
                    guard !acknowledgements.isEmpty else { continue }
                    let input = acknowledgements.removeFirst()
                    let succeeded = position != nil || status == "ok"
                    input.reply?.resume(returning: succeeded)
                    if let position {
                        reconcile(position)
                        if input.delta != .zero, let start = firstMove {
                            firstMove = nil
                            DeviceLog.shared.elapsed("桌面 · 云端确认光标", start)
                        }
                    }
                    if !succeeded {
                        if let last = desktopCursor.confirmed {
                            reconcile(Position(x: Int(last.x), y: Int(last.y), ack: nil))
                        }
                        computerError = "云电脑操作失败"
                        DeviceLog.shared.add("桌面 · 输入失败")
                    }
                @unknown default: break
                }
            }
        } onCancel: { socket.cancel(with: .goingAway, reason: nil) }
    }
    private func emit(_ body: [String: Any], delta: CGPoint = .zero, reply: CheckedContinuation<Bool, Never>? = nil) {
        guard let display, let bytes = try? JSONSerialization.data(withJSONObject: body) else {
            reply?.resume(returning: false)
            computerError = "正在连接桌面，请稍后重试"
            return
        }
        acknowledgements.append(PendingInput(delta: delta, reply: reply))
        display.send(.string(String(decoding: bytes, as: UTF8.self))) { [weak display] error in
            if error != nil { display?.cancel(with: .goingAway, reason: nil) }
        }
    }
    private var measuredMovement = false
    func movePointer(_ dx: Int, _ dy: Int) {
        guard display != nil, sharedScreen, dx != 0 || dy != 0 else { return }
        desktopCursor.advance(CGPoint(x: dx, y: dy))
        if !measuredMovement {
            firstMove = Date()
            measuredMovement = true
        }
        movement.x += dx
        movement.y += dy
        guard batching == nil else { return }
        batching = Task {
            do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
            flushMovement()
        }
    }
    func flushMovement() {
        batching?.cancel()
        batching = nil
        guard movement != (0, 0) else { return }
        emit(["action": "move", "dx": movement.x, "dy": movement.y],
             delta: CGPoint(x: movement.x, y: movement.y))
        movement = (0, 0)
    }
    func tapPointer(right: Bool) {
        guard sharedScreen else { return }
        flushMovement()
        emit(["action": "tap", "button": right ? 3 : 1])
    }
    func startComputer() {
        if config.cloud != nil {
            guard !preparingCloud else { return }
            stopDisplay()
            ready = nil
            cloudState = .checking
            computerError = nil
            warm()
            return
        }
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
                // The visible page attaches to the FC display as soon as prepare finishes.
                if config.cloud != nil { return }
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
        desktopFrame = frame
        if desktopPreview != nil { desktopPreview = nil }
        if config.cloud == nil { screenshot = Data(base64Encoded: frame.data) }
        if computerStatus != "已连接" { computerStatus = "已连接" }
    }
    func refreshComputer() async {
        guard !computerWorking, !computerPolling, desktopFrame != nil, let api = computerAPI, let id = computerSession else { return }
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
        var body: [String: Any] = ["action": action]
        if let text { body["text"] = text }; if let x { body["x"] = x }; if let y { body["y"] = y }; if let direction { body["direction"] = direction }
        if sharedScreen {
            flushMovement()
            computerError = nil
            let success = await withCheckedContinuation { emit(body, reply: $0) }
            if !success { computerError = "操作未确认完成，请检查画面。" }
            return
        }
        guard !computerWorking, desktopFrame != nil, let api = computerAPI, let id = computerSession else { return }
        let path = "/v1/sessions/\(id)/desktop/action"
        inputRevision += 1
        let revision = inputRevision
        computerWorking = true; computerError = nil
        defer { computerWorking = false }
        while computerPolling { do { try await Task.sleep(nanoseconds: 50_000_000) } catch { return } }
        guard revision == inputRevision, desktopFrame != nil else { return }
        do {
            let data = try await api.data(path, method: "POST", object: body)
            guard revision == inputRevision else { return }
            inputRevision += 1
            applyDesktop(try JSONDecoder().decode(DesktopFrame.self, from: data))
            renewLease()
        } catch { computerError = "操作未确认完成，请先刷新画面，避免重复执行。\n\(error.localizedDescription)" }
    }
    private func cleanComputer() async {
        let api = computerAPI, id = computerSession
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
        guard !run.activeWork else { return }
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
        guard runs[id]?.activeWork != true else { return }
        runs[id] = nil
        let chat = conversations.first { $0.id == id }
        if let remote = chat?.remoteID { let api = RuntimeAPI(config: config); Task { try? await api.close(id: remote) } }
        conversations.removeAll { $0.id == id }
        if activeID == id { activeID = nil; newConversation() }
        persist()
    }
}

// Each task retains its conversation identity across tab changes and streaming callbacks.
@MainActor private final class ChatRun {
    let id: UUID
    unowned let store: AppStore
    init(id: UUID, store: AppStore) { self.id = id; self.store = store }
    private var config: AppConfig { store.config }
    private var cloudRuntime: CloudRuntime { store.cloudRuntime }
    private var phone: PhoneBridge { store.phone }
    private var current: Conversation? { store.conversations.first { $0.id == id } }
    private var messages: [ChatMessage] { current?.messages ?? [] }
    private var modelHistory: [ChatMessage] { messages.filter { $0.memoryCommand != true } }
    private var remoteID: String? { current?.remoteID }
    private func update(_ change: (inout Conversation) -> Void) { store.update(id, change) }
    private func navigate(_ route: AppRoute) { if store.activeID == id { store.navigate(route) } }
    private func renewLease() { store.renewLease() }
    var activeWork: Bool { busy || live != nil || backgroundJobs > 0 }
    var canSend: Bool { !busy || live != nil }
    var busy = false { willSet { store.objectWillChange.send() } }
    var backgroundJobs = 0 { willSet { store.objectWillChange.send() } }
    var backgroundProgress: String? { willSet { if store.activeID == id { store.objectWillChange.send() } } }
    var connected = false { willSet { if store.activeID == id { store.objectWillChange.send() } } }
    var error: String? { willSet { if store.activeID == id { store.objectWillChange.send() } } }
    var activities: [ToolActivity] = [] { willSet { if store.activeID == id { store.objectWillChange.send() } } }
    var approvals: [PendingApproval] = [] { willSet { if store.activeID == id { store.objectWillChange.send() } } }
    var screenshot: Data? { willSet { if store.activeID == id { store.objectWillChange.send() } } }
    var reply: ChatMessage? { willSet { if store.activeID == id { store.objectWillChange.send() } } }
    var draft = "" { willSet { if store.activeID == id { store.objectWillChange.send() } } }
    var attachments: [ContextAttachment] = [] { willSet { if store.activeID == id { store.objectWillChange.send() } } }
    var pendingAttachments: [ContextAttachment] = [] { willSet { if store.activeID == id { store.objectWillChange.send() } } }
    var answeringApproval = false { willSet { if store.activeID == id { store.objectWillChange.send() } } }
    var pendingPrompt: String? { willSet { if store.activeID == id { store.objectWillChange.send() } } }
    private var live: URLSessionWebSocketTask? { willSet { store.objectWillChange.send() } }
    private var unconfirmed: Set<String> = []
    private var mainRunning = false
    private var task: Task<Void, Never>?
    private var cursor = 0
    private var hadRunError = false
    private var answeringLocally = false

    private func quickReply(_ prompt: String) async throws -> Bool {
        DeviceLog.shared.add("对话 · 本机回复")
        answeringLocally = true
        defer { answeringLocally = false }
        let oldAPI = RuntimeAPI(config: config)
        let question = ChatMessage(role: "user", text: prompt)
        var answer = ChatMessage(role: "assistant", text: "")
        do {
            let completed = try await LocalAgent(provider: config.agent.provider).answer(
                prompt, history: modelHistory, memories: store.memory?.recall(prompt) ?? []
            ) { text in
                guard !Task.isCancelled else { return }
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
                        chat.messages.append(question)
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
            store.memory?.consider(question, source: id, store: store)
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

    private func receiveDeck(_ deck: DeckRef, turn: String) async throws {
        guard let id = remoteID, deck.id.count == 64,
              deck.id.allSatisfy({ $0.isHexDigit }) else { throw APIError.message("演示文稿标识无效") }
        guard let row = messages.last(where: { $0.role == "assistant" && $0.turn == turn }) else { return }
        if let saved = row.attachments?.first(where: { $0.kind == "presentation" }),
           FileManager.default.fileExists(atPath: saved.url.path) { return }
        let bytes = try await RuntimeAPI(config: config).data("/v1/sessions/\(id)/decks/\(deck.id)")
        try Task.checkCancellation()
        guard id == remoteID else { throw CancellationError() }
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
    func send(_ text: String? = nil) {
        guard canSend else { return }
        var prompt = (text ?? draft).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty || !attachments.isEmpty else { return }
        if prompt.isEmpty { prompt = "请查看这些附件，概括其中的内容。" }
        if let reply { prompt = "「" + String(reply.text.prefix(180)) + "」\n" + prompt }
        if reply == nil, attachments.isEmpty, let memory = store.memory {
            let question = ChatMessage(role: "user", text: prompt, memoryCommand: true)
            if let result = memory.command(question, source: id) {
                draft = ""; error = nil
                update { chat in
                    if chat.messages.isEmpty { chat.title = "记忆" }
                    chat.messages.append(question)
                    chat.messages.append(ChatMessage(role: "assistant", text: result, memoryCommand: true))
                }
                return
            }
        }
        guard config.hasModel else { navigate(.modelSettings); return }
        let pendingAttachment = attachments
        guard config.agent.provider.vision || !pendingAttachment.contains(where: { $0.kind == "image" }) else { error = "当前模型未启用图片输入，请在模型设置中选择支持图片的模型。"; return }
        let full = AppStore.contextText(prompt, attachments: pendingAttachment)
        guard full.count <= 24_000 else { error = "任务和附件合计不能超过 24000 字符"; return }
        #if DEBUG && targetEnvironment(simulator)
        if ChatStorage.fixture != nil, ProcessInfo.processInfo.arguments.contains("-replyOnSend") {
            draft = ""
            Task { try? await store.replayStream(prompt: prompt) }
            return
        }
        #endif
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
        draft = ""; attachments = []; error = nil; busy = true; hadRunError = false; activities = []; approvals = []; store.tab = 0
        task = Task {
            var submitted = false
            defer { pendingPrompt = nil; pendingAttachments = []; busy = false }
            do {
                // A live conversation took the fast path above. Never classify a reply
                // to an in-flight task, a reconnect or a message with attachments.
                if pendingAttachment.isEmpty && (!config.hasRuntime || current?.status != "需要重连") {
                    if !config.hasRuntime {
                        if try await quickReply(prompt) { return }
                    } else {
                        let direct = try await SystemOne(provider: config.agent.provider)
                            .isSimple(prompt, history: modelHistory, hasRuntime: true)
                        try Task.checkCancellation()
                        if direct, try await quickReply(prompt) { return }
                    }
                }
                try Task.checkCancellation()
                guard config.hasRuntime else {
                    navigate(.desktopSettings)
                    throw APIError.message("这项操作需要云电脑，请先配置沙箱密钥。")
                }
                DeviceLog.shared.add("对话 · 连接 Pi")
                let api = try await store.ensureAgent()
                try Task.checkCancellation()
                let reply = try await api.connect(id: remoteID, history: modelHistory)
                try Task.checkCancellation()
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
                DeviceLog.shared.failure("对话", error)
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
        let frame = try RuntimeAPI.frame(requestID: id, text: AppStore.contextText(text, attachments: files),
            attachments: files, memories: store.memory?.recall(text) ?? [])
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
        if event.type == "tool" {
            let name = ["AI 搜索", "浏览器", "桌面软件", "browser", "computer", "subagent"].contains(event.name ?? "") ? event.name! : "工具"
            let status = ["running", "complete", "error"].contains(event.status ?? "") ? event.status! : "更新"
            DeviceLog.shared.add("对话 · " + name + " · " + status)
        }
        if ["ready", "accepted", "rejected", "background", "error", "complete"].contains(event.type) {
            DeviceLog.shared.add("对话 · " + event.type + (event.type == "background" ? " (\(event.count ?? 0))" : ""))
        }
        switch event.type {
        case "accepted", "rejected":
            if let request = event.requestId, unconfirmed.remove(request) != nil,
               event.type == "accepted",
               let question = messages.last(where: { $0.role == "user" && $0.turn == request }) {
                store.memory?.consider(question, source: id, store: store)
            }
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
    func reconnect() {
        guard !activeWork, let id = remoteID else { return }; busy = true; error = nil
        task = Task {
            defer { busy = false }
            do {
                DeviceLog.shared.add("对话 · 连接 Pi")
                let api = try await store.ensureAgent()
                let reply = try await api.connect(id: id, history: modelHistory)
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
        if pendingPrompt != nil || answeringLocally {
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
}
