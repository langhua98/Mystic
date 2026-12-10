import Foundation
import SwiftUI

/// 全局：记住电脑地址、对话列表。
@MainActor
final class AppModel: ObservableObject {
    @Published var serverText: String = UserDefaults.standard.string(forKey: "server") ?? ""
    @Published var connected = false
    @Published var connecting = false
    @Published var connectError: String?
    @Published var chats: [ChatSummary] = []
    @Published var listError: String?
    var autoConnectTried = false

    var api: API? {
        guard let u = API.normalize(serverText) else { return nil }
        return API(base: u)
    }

    var hostLabel: String {
        guard let u = API.normalize(serverText) else { return "" }
        return "\(u.host ?? ""):\(u.port ?? 8765)"
    }

    func connect() async {
        guard let api else {
            connectError = "地址格式不对。填电脑上「手机连接」里显示的地址，比如 192.168.1.5:8765"
            return
        }
        connecting = true
        connectError = nil
        defer { connecting = false }
        do {
            try await api.ping()
            UserDefaults.standard.set(serverText, forKey: "server")
            connected = true
            await refreshChats()
        } catch {
            connectError = error.localizedDescription
        }
    }

    func disconnect() {
        connected = false
        chats = []
    }

    func refreshChats() async {
        guard let api else { return }
        do {
            chats = try await api.chats()
            listError = nil
        } catch {
            listError = error.localizedDescription
        }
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
    let api: API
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

    init(api: API, chatId: String?, title: String?) {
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
                let wait: UInt64 = self.running ? 150_000_000 : 2_500_000_000   // 有任务在跑时 0.15 秒问一次，回答才能一点点出字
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
