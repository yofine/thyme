import Foundation

struct RuntimeAPI {
    let config: AppConfig
    var profileID: String?

    // Synchronize only durable settings. Gateway keys and endpoint URLs never enter the profile.
    func synchronized() async throws -> RuntimeAPI {
        let agent = config.agent, provider = agent.provider
        var profile: [String: Any] = [
            "version": 1,
            "provider": ["name": provider.name, "model": provider.model, "api": provider.api, "vision": provider.vision] as [String: Any],
            "phone": agent.phone, "connectorNames": agent.connectors.map(\.name)
        ]
        if let cloud = config.cloud { profile["desktopTemplate"] = cloud.template }
        let bytes = try await data("/v1/profile", method: "PUT", object: profile)
        struct Receipt: Decodable { let profileID: String; let deployment: String }
        let receipt = try JSONDecoder().decode(Receipt.self, from: bytes)
        guard receipt.deployment == "cloud-sandbox", receipt.profileID.count == 64 else {
            throw APIError.message("沙箱配置同步失败")
        }
        return RuntimeAPI(config: config, profileID: receipt.profileID)
    }
    private func request(_ path: String, method: String = "GET", body: Data? = nil) throws -> URLRequest {
        guard let base = URL(string: config.runtimeURL), let scheme = base.scheme,
              scheme == "https" || (scheme == "http" && ["localhost", "127.0.0.1", "::1", "[::1]"].contains(base.host ?? "")),
              base.user == nil, base.password == nil, base.query == nil, base.fragment == nil else {
            throw APIError.message("云端 Runtime 请使用 HTTPS；本机调试可使用 localhost。")
        }
        let url = URL(string: config.runtimeURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + path)!
        var r = URLRequest(url: url)
        r.httpMethod = method; r.httpBody = body; r.timeoutInterval = 150
        r.setValue("Bearer \(config.runtimeToken)", forHTTPHeaderField: "Authorization")
        if !config.gatewayToken.isEmpty { r.setValue(config.gatewayToken, forHTTPHeaderField: "e2b-traffic-access-token") }
        if body != nil { r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        return r
    }
    private func checked(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { throw APIError.message("Runtime 响应无效") }
        if !(200..<300).contains(http.statusCode) {
            let value = try? JSONSerialization.jsonObject(with: data) as? [String: String]
            throw APIError.message(value?["error"] ?? "Runtime 返回 \(http.statusCode)")
        }
    }
    func data(_ path: String, method: String = "GET", object: [String: Any]? = nil) async throws -> Data {
        let body = try object.map { try JSONSerialization.data(withJSONObject: $0, options: [.sortedKeys]) }
        let (data, response) = try await URLSession.shared.data(for: request(path, method: method, body: body))
        try checked(response, data: data); return data
    }
    func connect(id: String?, history: [ChatMessage] = []) async throws -> SessionReply {
        var object: [String: Any] = [:]
        if let profileID {
            let agent = config.agent
            let credentials: [String: Any] = [
                "provider": ["apiKey": agent.provider.apiKey, "baseUrl": agent.provider.baseUrl],
                "connectors": agent.connectors.map { ["url": $0.url, "token": $0.token] }
            ]
            // FC credentials stay in the phone. The runtime controls its own display.
            object["profileID"] = profileID
            object["credentials"] = credentials
        } else {
            guard config.cloud == nil else { throw APIError.message("请先同步沙箱配置") }
            object["config"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(config.agent))
        }
        if let id { object["id"] = id }
        // Keep the full transcript on device; bound the context restored to a fresh sandbox.
        var restored: [[String: Any]] = []; var contextBytes = 0; var imageCount = 0
        for message in history.reversed() where !message.text.isEmpty {
            let items = message.attachments ?? []
            let context = await AppStore.contextText(message.text, attachments: items)
            contextBytes += context.utf8.count
            if contextBytes > 48_000 || restored.count >= 500 { break }
            var entry: [String: Any] = ["role": message.role, "text": context]
            var images: [[String: String]] = []
            for item in items where item.kind == "image" && imageCount < 4 && config.agent.provider.vision {
                let data = try Data(contentsOf: item.url)
                images.append(["type": "image", "mimeType": "image/jpeg", "data": data.base64EncodedString()]); imageCount += 1
            }
            if !images.isEmpty { entry["images"] = images }
            restored.insert(entry, at: 0)
        }
        object["history"] = restored
        let bytes = try await data("/v1/sessions", method: "POST", object: object)
        return try JSONDecoder().decode(SessionReply.self, from: bytes)
    }
    func probe(_ connector: MCPConfig) async throws -> MCPProbe {
        let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(connector))
        return try JSONDecoder().decode(MCPProbe.self, from: await data("/v1/connectors/probe", method: "POST", object: ["connector": object]))
    }
    func live(id: String, after: Int) throws -> URLSessionWebSocketTask {
        var r = try request("/v1/sessions/\(id)/live?after=\(after)")
        var address = URLComponents(url: r.url!, resolvingAgainstBaseURL: false)!
        address.scheme = address.scheme == "https" ? "wss" : "ws"
        r.url = address.url
        r.timeoutInterval = 660
        let socket = URLSession.shared.webSocketTask(with: r)
        socket.maximumMessageSize = 12_000_000
        socket.resume()
        return socket
    }
    static func frame(requestID: String, text: String, attachments: [ContextAttachment]) throws -> URLSessionWebSocketTask.Message {
        let images = try attachments.filter { $0.kind == "image" }.map { item in
            ["type": "image", "mimeType": "image/jpeg", "data": try Data(contentsOf: item.url).base64EncodedString()]
        }
        let bytes = try JSONSerialization.data(withJSONObject: ["type": "prompt", "text": text, "images": images, "requestId": requestID])
        return .string(String(decoding: bytes, as: UTF8.self))
    }
    func stop(id: String) async throws { _ = try await data("/v1/sessions/\(id)/stop", method: "POST", object: [:]) }
    func close(id: String) async throws {
        let (bytes, response) = try await URLSession.shared.data(for: request("/v1/sessions/\(id)", method: "DELETE"))
        // Retrying cleanup after a cancelled response can find the session already gone.
        if (response as? HTTPURLResponse)?.statusCode == 404 { return }
        try checked(response, data: bytes)
    }
    func answer(session: String, approval: String, allowed: Bool, result: String) async throws {
        _ = try await data("/v1/sessions/\(session)/approvals/\(approval)", method: "POST", object: ["allowed": allowed, "result": result])
    }

}
enum APIError: LocalizedError {
    case message(String)
    var errorDescription: String? { switch self { case .message(let x): return x } }
}
