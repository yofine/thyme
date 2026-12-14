import Foundation
import Security
import CryptoKit

struct CloudSandboxConfig: Codable, Equatable {
    var apiKey = ""
    var apiUrl = "https://api.us-west-1.sandbox.aliyuncs.com"
    var domain = "us-west-1.sandbox.aliyuncs.com"
    static let desktopTemplate = "desktop-knxe"
    var template = CloudSandboxConfig.desktopTemplate
}

struct CloudLease: Codable {
    var id: String
    var cloud: CloudSandboxConfig
    var domain: String
    var envdToken: String
    var trafficToken: String
    var runtimeToken: String
    var expiresAt: Date
    var ready = false
    var sharedDesktop: Bool?
    var autoPause: Bool?
    func address(_ port: Int) -> String { "https://\(port)-\(id).\(domain)" }
}

/// The phone talks directly to FC; there is no local deployment broker.
@MainActor final class CloudRuntime {
    private(set) var lease: CloudLease?
    static let idleSeconds = 15 * 60
    private var loaded = false
    private(set) var deploying = false
    private func load() throws {
        if !loaded { lease = try SecureStore.read(CloudLease.self, account: "cloud-lease"); loaded = true }
    }
    private func persist() throws { try SecureStore.write(lease, account: "cloud-lease") }
    private func control(_ cloud: CloudSandboxConfig, _ path: String, method: String = "GET", body: [String: Any]? = nil) async throws -> (Data, Int) {
        guard let url = URL(string: cloud.apiUrl + path), url.scheme == "https", url.host != nil, url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else { throw APIError.message("沙箱 API 地址必须使用 HTTPS") }
        var request = URLRequest(url: url); request.httpMethod = method; request.timeoutInterval = 45
        request.setValue(cloud.apiKey, forHTTPHeaderField: "X-API-KEY")
        if let body { request.httpBody = try JSONSerialization.data(withJSONObject: body); request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) || status == 404 else { throw APIError.message("沙箱服务返回 \(status)，请检查凭证、地域和模板") }
        return (data, status)
    }
    enum DesktopState: Equatable {
        case checking, absent, paused, running, unavailable
    }

    // Observation must never call prepare(), which can create, resume or renew a lease.
    func inspectDesktop(_ config: AppConfig) async throws -> (DesktopState, RuntimeAPI?) {
        try load()
        guard let cloud = config.cloud, let value = lease, value.cloud == cloud,
              value.ready, value.sharedDesktop == true else { return (.absent, nil) }
        let (data, status) = try await control(cloud, "/sandboxes/\(value.id)")
        try Task.checkCancellation()
        guard lease?.id == value.id else { throw CancellationError() }
        if status == 404 { return (.absent, nil) }
        struct Info: Decodable { let state: String }
        switch try JSONDecoder().decode(Info.self, from: data).state {
        case "paused": return (.paused, nil)
        case "running":
            var connected = config
            connected.runtimeURL = value.address(8080)
            connected.runtimeToken = value.runtimeToken
            connected.gatewayToken = value.trafficToken
            return (.running, RuntimeAPI(config: connected))
        default: return (.unavailable, nil)
        }
    }

    func readyForChat(_ cloud: CloudSandboxConfig?) -> Bool {
        guard let lease, lease.cloud == cloud, lease.ready, lease.sharedDesktop == true else { return false }
        return lease.expiresAt > Date().addingTimeInterval(15)
    }
    // Never connect here. A late heartbeat must not wake an idle or replaced instance.
    func renew(_ id: String) async throws {
        guard let current = lease, current.id == id, current.ready, !deploying else { return }
        let (_, code) = try await control(current.cloud, "/sandboxes/\(id)/timeout", method: "POST",
                                          body: ["timeout": Self.idleSeconds])
        guard lease?.id == id else { return }
        guard code != 404 else { throw APIError.message("云电脑已断开，请重新连接") }
        lease?.expiresAt = Date().addingTimeInterval(TimeInterval(Self.idleSeconds))
        try persist()
    }
    func release() async throws {
        try load()
        guard let value = lease else { return }
        _ = try await control(value.cloud, "/sandboxes/\(value.id)", method: "DELETE")
        lease = nil; try persist()
    }
    func prepare(_ config: AppConfig, progress: (String) -> Void) async throws -> RuntimeAPI {
        guard let cloud = config.cloud else { return RuntimeAPI(config: config) }
        guard !deploying else { throw APIError.message("Agent 正在部署，请稍候") }
        deploying = true; defer { deploying = false }
        try load()
        if var value = lease, value.cloud == cloud, value.ready, value.sharedDesktop == true, value.autoPause == true {
            let path = "/sandboxes/\(value.id)"
            let (data, status) = try await control(cloud, path)
            if status != 404 {
                // The local timeout is only a hint. FC may have paused this instance.
                struct Info: Decodable { let state: String }
                let info = try JSONDecoder().decode(Info.self, from: data)
                switch info.state {
                case "paused":
                    progress("正在唤醒云沙箱…")
                    let (reply, code) = try await control(cloud, path + "/connect", method: "POST", body: ["timeout": Self.idleSeconds])
                    guard code != 404,
                          let result = try JSONSerialization.jsonObject(with: reply) as? [String: Any],
                          result["sandboxID"] as? String == value.id else {
                        throw APIError.message("未能唤醒原沙箱，请重新连接")
                    }
                    if let token = result["trafficAccessToken"] as? String, !token.isEmpty { value.trafficToken = token }
                    if let token = result["envdAccessToken"] as? String, !token.isEmpty { value.envdToken = token }
                case "running":
                    progress("正在连接 Agent…")
                    let (_, code) = try await control(cloud, path + "/timeout", method: "POST", body: ["timeout": Self.idleSeconds])
                    guard code != 404 else { throw APIError.message("沙箱已过期，请重新连接") }
                default:
                    throw APIError.message("沙箱正在切换状态，请稍后重试")
                }
                value.expiresAt = Date().addingTimeInterval(TimeInterval(Self.idleSeconds))
                lease = value
                try persist()
                try Task.checkCancellation()
                var connected = config
                connected.runtimeURL = value.address(8080)
                connected.runtimeToken = value.runtimeToken
                connected.gatewayToken = value.trafficToken
                let api = try await RuntimeAPI(config: connected).synchronized()
                progress("Agent 已连接")
                return api
            }
            lease = nil
            try persist()
        }
        // Do not create a second instance until the previous lease has been released.
        try await release()
        guard let archive = Bundle.main.url(forResource: "agent-runtime", withExtension: "tar.gz") else { throw APIError.message("App 缺少 Agent 安装包，请重新构建") }
        let payload = try Data(contentsOf: archive)
        var random = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, random.count, &random) == errSecSuccess else { throw APIError.message("无法生成服务凭证") }
        let token = Data(random).base64EncodedString()
        do {
            progress("正在创建云沙箱…")
            let (data, status) = try await control(cloud, "/sandboxes", method: "POST", body: [
                "templateID": cloud.template, "timeout": Self.idleSeconds, "autoPause": true, "secure": true,
                "allow_internet_access": true, "network": ["allowPublicTraffic": false],
                "metadata": ["app": "thyme", "purpose": "ios-agent"],
                "envVars": ["THYME_DESKTOP": "shared", "DISPLAY": ":0", "STARLIGHT_TOKEN": token, "PORT": "8080", "HOST": "0.0.0.0", "DATA_DIR": "/tmp/thyme-data", "RUNTIME_LOCATION": "cloud-sandbox"]
            ])
            guard status != 404, let object = try JSONSerialization.jsonObject(with: data) as? [String: Any], let id = object["sandboxID"] as? String else { throw APIError.message("创建沙箱失败") }
            lease = CloudLease(id: id, cloud: cloud, domain: (object["domain"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? cloud.domain,
                               envdToken: object["envdAccessToken"] as? String ?? "", trafficToken: object["trafficAccessToken"] as? String ?? "", runtimeToken: token, expiresAt: Date().addingTimeInterval(TimeInterval(Self.idleSeconds)))
            // Save immediately, before upload/install, so failures and app restarts retain cleanup ownership.
            try persist(); try Task.checkCancellation()
            let value = lease!
            guard !value.envdToken.isEmpty, !value.trafficToken.isEmpty else {
                throw APIError.message("沙箱未返回私有网关凭证，请检查模板与网络配置")
            }
            progress("正在上传 Agent…")
            // FC rejects a request above 32 MiB. Upload ordered 16 MiB parts,
            // then assemble and verify before running anything from the archive.
            let partSize = 16 * 1024 * 1024
            let count = (payload.count + partSize - 1) / partSize
            for part in 0..<count {
                try Task.checkCancellation()
                progress("正在上传 Agent（\(part + 1)/\(count)）…")
                let start = part * partSize
                try await upload(payload.subdata(in: start..<min(start + partSize, payload.count)), path: String(format: "/tmp/aha-runtime.part%03d", part), lease: value)
            }
            progress("正在安装 Pi Agent 依赖…")
            let digest = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
            let assemble = "set -e\ncat /tmp/aha-runtime.part* > /tmp/aha-runtime.tar.gz\necho '\(digest)  /tmp/aha-runtime.tar.gz' | sha256sum -c -\n"
            try await command(assemble + Self.bootstrap, lease: value)
            progress("正在连接 Agent…")
            var connected = config; connected.runtimeURL = value.address(8080); connected.runtimeToken = token; connected.gatewayToken = value.trafficToken
            progress("正在同步配置…")
            let api = try await RuntimeAPI(config: connected).synchronized()
            let (_, renewalCode) = try await control(cloud, "/sandboxes/\(value.id)/timeout", method: "POST", body: ["timeout": Self.idleSeconds])
            guard renewalCode != 404 else { throw APIError.message("云电脑已断开，请重新连接") }
            lease?.sharedDesktop = true; lease?.autoPause = true; lease?.ready = true; lease?.expiresAt = Date().addingTimeInterval(TimeInterval(Self.idleSeconds)); try persist()
            progress("Agent 已连接"); return api
        } catch {
            let original = error
            // An unstructured cleanup task remains usable when the deployment task was cancelled.
            do { try await Task { try await self.release() }.value }
            catch { throw APIError.message("部署未完成，请重试释放。") }
            progress("Agent 未连接")
            throw original
        }
    }
    private func envdRequest(_ path: String, lease: CloudLease) -> URLRequest {
        var request = URLRequest(url: URL(string: lease.address(49983) + path)!)
        request.httpMethod = "POST"; request.timeoutInterval = 240
        request.setValue(lease.envdToken, forHTTPHeaderField: "X-Access-Token")
        request.setValue(lease.trafficToken, forHTTPHeaderField: "e2b-traffic-access-token")
        request.setValue(lease.id, forHTTPHeaderField: "E2b-Sandbox-Id")
        request.setValue("49983", forHTTPHeaderField: "E2b-Sandbox-Port")
        request.setValue("Basic " + Data("user:".utf8).base64EncodedString(), forHTTPHeaderField: "Authorization")
        return request
    }
    private func upload(_ payload: Data, path: String, lease: CloudLease) async throws {
        let boundary = UUID().uuidString
        var request = envdRequest("/files?path=\(path)&username=user", lease: lease)
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        var body = Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(path)\"\r\nContent-Type: application/octet-stream\r\n\r\n".utf8)
        body.append(payload); body.append(Data("\r\n--\(boundary)--\r\n".utf8)); request.httpBody = body
        let (_, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw APIError.message("Agent 安装包上传失败（HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)）") }
    }
    private func command(_ command: String, lease: CloudLease) async throws {
        var request = envdRequest("/process.Process/Start", lease: lease)
        request.setValue("application/connect+json", forHTTPHeaderField: "Content-Type")
        request.setValue("1", forHTTPHeaderField: "Connect-Protocol-Version")
        request.setValue("210000", forHTTPHeaderField: "Connect-Timeout-Ms")
        let json = try JSONSerialization.data(withJSONObject: ["process": ["cmd": "/bin/bash", "args": ["-l", "-c", command]], "stdin": false])
        let n = UInt32(json.count)
        var body = Data([0, UInt8((n >> 24) & 255), UInt8((n >> 16) & 255), UInt8((n >> 8) & 255), UInt8(n & 255)])
        body.append(json); request.httpBody = body
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw APIError.message("无法启动 Agent 安装命令") }
        var offset = 0; var exited = false
        while offset + 5 <= data.count {
            let flag = data[offset]
            let size = data[(offset + 1)..<(offset + 5)].reduce(0) { ($0 << 8) | Int($1) }
            offset += 5
            guard size <= data.count - offset else { throw APIError.message("部署响应不完整") }
            let object = try JSONSerialization.jsonObject(with: data.subdata(in: offset..<(offset + size))) as? [String: Any]
            offset += size
            if flag & 2 != 0, object?["error"] != nil { throw APIError.message("Agent 安装命令失败或超时") }
            if let event = object?["event"] as? [String: Any], let end = event["end"] as? [String: Any] {
                guard (end["exitCode"] as? Int ?? 0) == 0, end["exited"] as? Bool == true else { throw APIError.message("Agent 安装失败，请检查模板联网能力后重试") }
                exited = true
            }
        }
        guard exited, offset == data.count else { throw APIError.message("未收到 Agent 安装完成结果") }
    }
    private static let bootstrap = """
    set -e
    mkdir -p /tmp/aha
    tar -xzf /tmp/aha-runtime.tar.gz -C /tmp/aha
    cd /tmp/aha
    export DISPLAY=:0
    if ! xdpyinfo >/dev/null 2>&1; then
      nohup Xvfb :0 -screen 0 1280x800x24 -dpi 96 -nolisten tcp >/tmp/thyme-display.log 2>&1 </dev/null &
      for attempt in $(seq 1 40); do xdpyinfo >/dev/null 2>&1 && break; sleep 0.25; done
    fi
    xdpyinfo >/dev/null
    if ! pgrep -x xfwm4 >/dev/null; then
      nohup startxfce4 >/tmp/thyme-desktop.log 2>&1 </dev/null &
    fi
    sh install.sh > /tmp/aha-install.log 2>&1
    for attempt in $(seq 1 30); do pgrep -x xfwm4 >/dev/null && pgrep -x xfdesktop >/dev/null && break; sleep 0.5; done
    pgrep -x xfwm4 >/dev/null && pgrep -x xfdesktop >/dev/null || exit 1
    nohup ./node/bin/node dist/index.js > /tmp/aha-agent.log 2>&1 < /dev/null &
    curl --fail --retry 12 --retry-connrefused --retry-delay 1 --max-time 3 -s http://localhost:8080/v1/health > /dev/null
    """
}
