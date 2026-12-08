import Foundation

struct APIError: LocalizedError {
    let message: String
    /// 网络层失败（连不上），不是电脑返回的错误。只有这种才值得换线路。
    var network = false
    var errorDescription: String? { message }
}

/// 跟电脑上的 Mystic（server.py）说话。
struct API {
    let base: URL
    /// 户外连接密钥。有值 = 走云端中转（base 是中转地址），没有 = 直连家里电脑。
    var key: String? = nil
    /// 单次请求超时；直连探测时会调小。
    var timeout: TimeInterval? = nil

    var isRelay: Bool { key != nil }

    /// 把用户填的地址整理成 http://ip:端口/ 。只填 IP 时默认 8765 端口。
    static func normalize(_ raw: String) -> URL? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }
        if !s.lowercased().hasPrefix("http://") && !s.lowercased().hasPrefix("https://") { s = "http://" + s }
        guard var comps = URLComponents(string: s), let host = comps.host, !host.isEmpty else { return nil }
        if comps.port == nil { comps.port = 8765 }
        comps.path = "/"
        comps.query = nil
        return comps.url
    }

    /// 解析电脑上 mystic_bridge 打印的户外连接码：https://中转地址#密钥
    static func parseRemote(_ raw: String) -> API? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let hash = s.firstIndex(of: "#") else { return nil }
        let key = String(s[s.index(after: hash)...]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard key.count >= 24, var comps = URLComponents(string: String(s[..<hash])),
              let scheme = comps.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = comps.host, !host.isEmpty else { return nil }
        // 公网只允许 https，避免密钥被明文传输
        if scheme == "http" && !(host.hasPrefix("192.168.") || host.hasPrefix("10.") || host.hasPrefix("127.")) { return nil }
        comps.path = "/"
        comps.query = nil
        comps.fragment = nil
        guard let u = comps.url else { return nil }
        return API(base: u, key: key)
    }

    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 25
        cfg.waitsForConnectivity = false
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: cfg)
    }()

    private func url(_ path: String, _ query: [String: String] = [:]) -> URL {
        var comps = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { comps.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) } }
        return comps.url!
    }

    private func run<T: Decodable>(_ req: URLRequest, _ type: T.Type) async throws -> T {
        var req = req
        req.timeoutInterval = timeout ?? (isRelay ? 25 : 8)
        if let key { req.setValue(key, forHTTPHeaderField: "X-Mystic-Key") }
        let data: Data, resp: URLResponse
        do {
            (data, resp) = try await API.session.data(for: req)
        } catch let e as URLError {
            if isRelay {
                switch e.code {
                case .notConnectedToInternet: throw APIError(message: "手机没联网。", network: true)
                case .timedOut: throw APIError(message: "连不上云端中转：超时了，手机网络不好？", network: true)
                default: throw APIError(message: "连不上云端中转：\(e.localizedDescription)", network: true)
                }
            }
            switch e.code {
            case .timedOut: throw APIError(message: "连不上电脑：超时了。电脑开着吗？手机和电脑在同一个 WiFi 吗？", network: true)
            case .cannotConnectToHost, .cannotFindHost:
                throw APIError(message: "连不上电脑：地址不对，或者电脑上的 Mystic 没开。", network: true)
            case .notConnectedToInternet: throw APIError(message: "手机没联网。", network: true)
            default: throw APIError(message: "连不上电脑：\(e.localizedDescription)", network: true)
            }
        }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 && isRelay { throw APIError(message: "户外连接码不对，请重新从电脑上复制。") }
        if code == 403 && !isRelay { throw APIError(message: "电脑拒绝了连接：只允许家里 WiFi 或 Tailscale 里的设备。") }
        if code >= 400 {
            let msg = (try? JSONDecoder().decode([String: String].self, from: data))?["error"]
            throw APIError(message: msg ?? "电脑返回错误（\(code)）")
        }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw APIError(message: "看不懂电脑返回的内容，可能电脑上的 Mystic 版本不对。")
        }
    }

    private func get<T: Decodable>(_ path: String, _ query: [String: String] = [:], as type: T.Type) async throws -> T {
        try await run(URLRequest(url: url(path, query)), type)
    }

    private func post<T: Decodable>(_ path: String, _ body: [String: Any], as type: T.Type) async throws -> T {
        var req = URLRequest(url: url(path))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return try await run(req, type)
    }

    struct Ping: Decodable { let app: String? }
    struct Sent: Decodable { let id: String }
    struct OK: Decodable { let ok: Bool? }

    func ping() async throws {
        let p = try await get("api/ping", as: Ping.self)
        if p.app != "Mystic" { throw APIError(message: "这个地址上不是 Mystic。") }
    }

    func chats() async throws -> [ChatSummary] {
        try await get("api/chats", as: [ChatSummary].self)
    }

    func chat(_ id: String, version: Int?) async throws -> ChatDetail {
        var q = ["id": id]
        if let v = version { q["v"] = String(v) }
        return try await get("api/chat", q, as: ChatDetail.self)
    }

    /// 发一句话；id 为空表示开新对话。返回对话 id。
    func send(chatId: String?, text: String) async throws -> String {
        var body: [String: Any] = ["text": text]
        if let id = chatId { body["id"] = id }
        return try await post("api/send", body, as: Sent.self).id
    }

    /// 选一个选项；program 为空表示取消。
    func choose(chatId: String, item: String, program: String) async throws {
        _ = try await post("api/choose", ["id": chatId, "item": item, "program": program], as: OK.self)
    }

    func stop(chatId: String) async throws {
        _ = try await post("api/stop", ["id": chatId], as: OK.self)
    }

    func delete(chatId: String) async throws {
        _ = try await post("api/delete", ["id": chatId], as: OK.self)
    }
}
