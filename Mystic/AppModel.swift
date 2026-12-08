import Foundation
import SwiftUI

/// 全局：记住电脑地址、户外连接码、对话列表。
@MainActor
final class AppModel: ObservableObject {
    @Published var serverText: String = UserDefaults.standard.string(forKey: "server") ?? ""
    @Published var remoteText: String = UserDefaults.standard.string(forKey: "remote") ?? ""
    @Published var connected = false
    @Published var connecting = false
    @Published var connectError: String?
    @Published var chats: [ChatSummary] = []
    @Published var listError: String?
    /// 当前实际在用的线路（家里直连 或 云端中转）
    @Published private(set) var api: API?
    var autoConnectTried = false

    var hostLabel: String {
        guard let api else { return "" }
        if api.isRelay { return "户外中转（\(api.base.host ?? "")）" }
        return "家里 WiFi（\(api.base.host ?? ""):\(api.base.port ?? 8765)）"
    }

    /// 先试家里直连（短超时），不通再走云端中转。
    func connect() async {
        let lan = API.normalize(serverText).map { API(base: $0) }
        let remoteFilled = !remoteText.trimmingCharacters(in: .whitespaces).isEmpty
        let remote = API.parseRemote(remoteText)
        if lan == nil && !remoteFilled {
            connectError = "请填电脑地址，或者户外连接码。"
            return
        }
        if remoteFilled && remote == nil {
            connectError = "户外连接码格式不对。要完整复制电脑上显示的那一整行（https:// 开头，中间有 #）。"
            return
        }
        connecting = true
        connectError = nil
        defer { connecting = false }

        var errors: [(String, String)] = []
        if var probe = lan {
            probe.timeout = remote == nil ? 8 : 3
            do {
                try await probe.ping()
                use(API(base: probe.base))
                await refreshChats()
                return
            } catch {
                errors.append(("家里直连", error.localizedDescription))
            }
        }
        if let remote {
            do {
                try await remote.ping()
                use(remote)
                await refreshChats()
                return
            } catch {
                errors.append(("户外中转", error.localizedDescription))
            }
        }
        connectError = errors.count == 1 ? errors[0].1 : errors.map { "\($0.0)：\($0.1)" }.joined(separator: "\n")
    }

    private func use(_ a: API) {
        UserDefaults.standard.set(serverText, forKey: "server")
        UserDefaults.standard.set(remoteText, forKey: "remote")
        api = a
        connected = true
    }

    func disconnect() {
        connected = false
        api = nil
        chats = []
    }

    func refreshChats() async {
        guard let api else { return }
        do {
            chats = try await api.chats()
            listError = nil
        } catch {
            if (error as? APIError)?.network == true, await reroute(), let again = self.api, let list = try? await again.chats() {
                chats = list
                listError = nil
            } else {
                listError = error.localizedDescription
            }
        }
    }

    private var rerouting = false

    /// 当前线路断了（比如出门离开了家里 WiFi）：换另一条线路试试。换成功返回 true。
    func reroute() async -> Bool {
        guard connected, !rerouting, let current = api else { return false }
        rerouting = true
        defer { rerouting = false }
        var candidates: [API] = []
        if let r = API.parseRemote(remoteText) { candidates.append(r) }
        if let u = API.normalize(serverText) { candidates.append(API(base: u, timeout: 3)) }
        for var c in candidates where c.base != current.base {
            if (try? await c.ping()) != nil {
                c.timeout = nil
                api = c
                return true
            }
        }
        return false
    }

    func delete(_ chat: ChatSummary) async {
        guard let api else { return }
        try? await api.delete(chatId: chat.id)
        await refreshChats()
    }
}

/// 一个对话：发消息、轮询执行进度、选项/确认、停止。
@MainActor
final class ChatModel: ObservableObject {
    private(set) var api: API
    private weak var app: AppModel?
    @Published var chatId: String?
    @Published var title: String = "新对话"
    @Published var items: [Item] = []
    @Published var running = false
    @Published var thinking = ""
    @Published var live: [String] = []
    @Published var error: String?
    @Published var sending = false
    private var version: Int?
    private var pollTask: Task<Void, Never>?

    init(app: AppModel, api: API, chatId: String?, title: String?) {
        self.app = app
        self.api = api
        self.chatId = chatId
        if let title { self.title = title }
    }

    func start() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refresh()
                let wait: UInt64 = self.running ? 700_000_000 : 2_500_000_000
                try? await Task.sleep(nanoseconds: wait)
            }
        }
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    func refresh() async {
        guard let id = chatId else { return }
        do {
            let d = try await api.chat(id, version: version)
            error = nil
            if d.same == true { return }
            if let items = d.items { self.items = items }
            if let t = d.title { title = t }
            running = d.running ?? false
            thinking = d.thinking ?? ""
            live = d.live ?? []
            version = d.version
        } catch {
            // 线路断了就换一条（家里 WiFi ⇄ 户外中转），下一轮轮询自动用新线路
            if let app, (error as? APIError)?.network == true {
                if let cur = app.api, cur.base != api.base { api = cur; return }  // 别处已经换好了
                if await app.reroute(), let next = app.api { api = next; return }
            }
            self.error = error.localizedDescription
        }
    }

    func send(_ text: String) async {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !sending else { return }
        sending = true
        defer { sending = false }
        do {
            let id = try await api.send(chatId: chatId, text: t)
            if chatId == nil {
                chatId = id
                title = String(t.split(separator: "\n").first ?? "").prefix(24).description
            }
            running = true
            version = nil
            await refresh()
            if pollTask == nil { start() }
        } catch {
            self.error = error.localizedDescription
        }
    }

    func choose(_ item: Item, program: String) async {
        guard let id = chatId else { return }
        do {
            try await api.choose(chatId: id, item: item.id, program: program)
            version = nil
            await refresh()
        } catch {
            self.error = error.localizedDescription
        }
    }

    func stop() async {
        guard let id = chatId else { return }
        try? await api.stop(chatId: id)
        await refresh()
    }
}
