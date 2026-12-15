import Foundation

struct ProviderConfig: Codable, Equatable {
    var name = "DeepSeek"
    var api = "openai-completions"
    var baseUrl = "https://api.deepseek.com"
    var model = "deepseek-flash"
    var apiKey = ""
    var vision = true

    static let bailian = ProviderConfig(
        name: "百炼", baseUrl: "https://token-plan.cn-beijing.maas.aliyuncs.com/compatible-mode/v1",
        model: "qwen3.8-flash")
    #if os(iOS)
    static let bailianStandardURL = "https://dashscope.aliyuncs.com/compatible-mode/v1"
    var isBailian: Bool {
        name == Self.bailian.name && api == Self.bailian.api &&
            (baseUrl == Self.bailian.baseUrl || baseUrl == Self.bailianStandardURL)
    }
    static func bailian(key: String, model: String) -> Self {
        var provider = Self.bailian
        provider.apiKey = key
        if key.hasPrefix("sk-") && !key.hasPrefix("sk-sp-") {
            provider.baseUrl = Self.bailianStandardURL
        }
        if !model.isEmpty { provider.model = model }
        return provider
    }
    #endif
    static let presets = [
        ProviderConfig(), bailian,
        ProviderConfig(name: "OpenAI", api: "openai-responses", baseUrl: "https://api.openai.com/v1", model: ""),
        ProviderConfig(name: "Anthropic", api: "anthropic-messages", baseUrl: "https://api.anthropic.com", model: "")
    ]
}
struct DesktopConfig: Codable, Equatable {
    var apiKey = ""
    var apiUrl = ""
    var domain = ""
    var template = ""
}
struct MCPConfig: Codable, Equatable, Identifiable {
    var id: String { name + url }
    var name = ""
    var url = ""
    var token = ""
}
struct AgentConfig: Codable, Equatable {
    #if os(iOS)
    var provider = ProviderConfig.bailian
    #else
    var provider = ProviderConfig()
    #endif
    var desktop: DesktopConfig?
    var phone: [String] = []
    var connectors: [MCPConfig] = []
}
struct AppConfig: Codable, Equatable {
    var runtimeURL = "http://localhost:8080"
    var runtimeToken = ""
    var gatewayToken = ""
    var agent = AgentConfig()
    var cloud: CloudSandboxConfig?
    var searchAPIKey: String?
    var hasRuntime: Bool { cloud != nil || !runtimeToken.isEmpty }
    #if os(iOS)
    var hasModel: Bool { agent.provider.isBailian && !agent.provider.apiKey.isEmpty }
    #else
    var hasModel: Bool { !agent.provider.apiKey.isEmpty }
    #endif
    var isReady: Bool { hasRuntime && hasModel }
    var hasDesktop: Bool { cloud != nil || agent.desktop != nil }
    mutating func removeCloud() {
        cloud = nil
        agent.desktop = nil
        runtimeToken = ""
        gatewayToken = ""
        runtimeURL = AppConfig().runtimeURL
    }
    mutating func configureCloud(_ value: CloudSandboxConfig) {
        var sandbox = value
        sandbox.template = CloudSandboxConfig.desktopTemplate
        cloud = sandbox
        // Old local-debug sessions may still have an independent desktop config.
        agent.desktop = nil
        runtimeURL = "http://localhost:8080"
        runtimeToken = ""
        gatewayToken = ""
    }
}
struct ChatMessage: Codable, Identifiable {
    var turn: String?
    var id = UUID()
    var role: String
    var text: String
    var date = Date()
    var attachments: [ContextAttachment]?
    // Local control messages must not be replayed as prompts during sync.
    var memoryCommand: Bool?
}
struct Conversation: Codable, Identifiable {
    var id = UUID()
    var remoteID: String?
    var title = "新对话"
    var messages: [ChatMessage] = []
    var updatedAt = Date()
    var status = "未开始"
}
struct ToolActivity: Identifiable {
    var id: String
    var name: String
    var status: String
}
struct PendingApproval: Decodable, Identifiable {
    var id: String
    var action: String
    var args: [String: JSONValue]
    var device: Bool
    var detail: String {
        args.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value.display)" }.joined(separator: "\n")
    }
}
indirect enum JSONValue: Codable {
    case string(String), number(Double), bool(Bool), object([String: JSONValue]), array([JSONValue]), null
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .number(n) }
        else if let o = try? c.decode([String: JSONValue].self) { self = .object(o) }
        else { self = .array(try c.decode([JSONValue].self)) }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let x): try c.encode(x)
        case .number(let x): try c.encode(x)
        case .bool(let x): try c.encode(x)
        case .object(let x): try c.encode(x)
        case .array(let x): try c.encode(x)
        case .null: try c.encodeNil()
        }
    }
    var display: String {
        switch self {
        case .string(let x): return x
        case .number(let x): return String(x)
        case .bool(let x): return String(x)
        case .null: return "null"
        default: return (try? String(data: JSONEncoder().encode(self), encoding: .utf8)) ?? ""
        }
    }
}
struct DeckRef: Decodable {
    let id: String
    let name: String
    let pages: Int
    let outline: String
}
struct RuntimeEvent: Decodable {
    var deck: DeckRef?
    var id: Int?
    var requestId: String?
    var turn: String?
    var count: Int?
    var busy: Bool?
    var type: String
    var text: String?
    var message: String?
    var callId: String?
    var name: String?
    var status: String?
    var data: String?
    var approval: PendingApproval?
    var approvalId: String?
    var cancelled: Bool?
}
struct SessionReply: Decodable {
    struct History: Decodable { var role: String; var text: String; var turn: String?; var deck: DeckRef? }
    var background: Int?
    var id: String
    var lastEventId: Int
    var busy: Bool
    var history: [History]
    var approvals: [PendingApproval]
    var cancelled: Bool?
    var error: String?
}


enum AppRoute: Hashable {
    #if os(iOS)
    case diagnostics, look, icons, growth, memory(UUID)
    #endif
    case settings, computer, connectors, attachments, modelSettings, runtimeSettings, desktopSettings, advancedSettings
    case connector(PhoneCapability)
    case mcp(MCPPreset)
    case goal(String)
}
enum PhoneCapability: String, CaseIterable, Identifiable {
    case calendar, reminders, browser, shortcuts
    var id: String { rawValue }
    var title: String { switch self { case .calendar: return "日历"; case .reminders: return "提醒事项"; case .browser: return "浏览器"; case .shortcuts: return "快捷指令" } }
    var icon: String { switch self { case .calendar: return "calendar"; case .reminders: return "checklist"; case .browser: return "globe"; case .shortcuts: return "square.stack.3d.up" } }
    var detail: String { switch self { case .calendar: return "读取未来七天的日程"; case .reminders: return "创建一条提醒"; case .browser: return "在手机上打开 HTTPS 网页"; case .shortcuts: return "运行你已安装的快捷指令，调用其支持的 App 操作" } }
}

enum MCPPreset: String, CaseIterable, Identifiable {
    case dingtalk, luckin, mcdonalds, custom
    var id: String { rawValue }
    var title: String { switch self { case .dingtalk: return "钉钉"; case .luckin: return "瑞幸咖啡"; case .mcdonalds: return "麦当劳中国"; case .custom: return "自定义 MCP" } }
    var icon: String { switch self { case .dingtalk: return "bubble.left.and.bubble.right"; case .luckin: return "cup.and.saucer"; case .mcdonalds: return "fork.knife"; case .custom: return "puzzlepiece.extension" } }
    var endpoint: String { switch self { case .mcdonalds: return "https://mcp.mcd.cn"; case .luckin: return "https://gwmcp.lkcoffee.com/order/user/mcp"; default: return "" } }
    var portal: URL? { switch self { case .mcdonalds: return URL(string: "https://open.mcd.cn/mcp"); case .luckin: return URL(string: "https://open.lkcoffee.com/mcp"); case .dingtalk: return URL(string: "https://aihub.dingtalk.com"); case .custom: return nil } }
    var guidance: String { switch self {
        case .dingtalk: return "在钉钉官方市场登录账号，选择文档、待办或日历等服务，获取完整 StreamableHttp 地址（含 key 参数）。每个服务需要各自的连接。"
        case .mcdonalds: return "在麦当劳官方平台用手机号登录，激活 MCP 并同意服务协议，复制你的 MCP Token。"
        case .luckin: return "在瑞幸官方 AI 开放平台登录账号，获取 MCP Token，再回到这里完成连接。"
        case .custom: return "填写支持 Streamable HTTP 的 MCP 地址和可选 Bearer Token。"
    } }
}
struct MCPProbe: Decodable {
    struct Tool: Decodable, Identifiable { var name: String; var description: String; var id: String { name } }
    var tools: [Tool]
}

struct DesktopFrame: Decodable {
    var data: String
    var width: Int
    var height: Int
    var idleExpiresAt: Double
    var expiresAt: Double
    var idleDeadline: Date { Date(timeIntervalSince1970: idleExpiresAt / 1000) }
}

extension ToolActivity {
    var title: String { Self.title(for: name) }
    static func title(for name: String) -> String {
        switch name {
        case "computer", "computer.screenshot": return "查看云电脑"
        case "computer.click": return "点击桌面"
        case "computer.type": return "输入文字"
        case "computer.press": return "按下快捷键"
        case "computer.scroll": return "滚动页面"
        case "computer.open_url", "browser.open": return "打开网页"
        case "browser.click": return "点击网页元素"
        case "browser.fill": return "填写网页表单"
        case "browser.press": return "在网页按键"
        case "browser.select": return "切换标签页"
        case "browser.close": return "关闭标签页"
        case "browser.scroll": return "滚动网页"
        case "phone_calendar": return "读取手机日历"
        case "phone_reminder": return "创建提醒事项"
        case "phone_open_url": return "在手机打开网页"
        case "phone_shortcut": return "运行快捷指令"
        default: return name.replacingOccurrences(of: "_", with: " ")
        }
    }
}
import Combine
import OSLog

/// Only record fixed stage names, elapsed time and numeric errors. Never log payloads or URLs.
@MainActor final class DeviceLog: ObservableObject {
    static let shared = DeviceLog()
    private let logger = Logger(subsystem: "thyme", category: "diagnostics")
    private static let key = "thyme.diagnostics"
    @Published private(set) var lines = UserDefaults.standard.stringArray(forKey: key) ?? []
    func add(_ event: String) {
        logger.info("\(event, privacy: .public)")
        lines = Array((lines + [Date().formatted(date: .omitted, time: .standard) + "  " + event]).suffix(150))
        UserDefaults.standard.set(lines, forKey: Self.key)
    }
    func failure(_ stage: String, _ error: Error) {
        add("\(stage)失败 (\((error as NSError).code))")
    }
    func elapsed(_ stage: String, _ start: Date) {
        add("\(stage) · \(Int(Date().timeIntervalSince(start) * 1000)) ms")
    }
    func clear() { lines = []; UserDefaults.standard.removeObject(forKey: Self.key) }
}
