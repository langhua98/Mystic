import SwiftUI

struct ChatRoute: Hashable {
    let id: String?
    let title: String?
    let token = UUID()
}

/// 对话列表。
struct ChatListView: View {
    @EnvironmentObject var app: AppModel
    @State private var path: [ChatRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if let err = app.listError {
                    Text(err).font(.footnote).foregroundStyle(Theme.bad)
                        .listRowBackground(Theme.bg)
                }
                if app.chats.isEmpty && app.listError == nil {
                    Text("还没有对话。点右上角开始一个。")
                        .foregroundStyle(Theme.muted)
                        .listRowBackground(Theme.bg)
                }
                ForEach(app.chats) { c in
                    NavigationLink(value: ChatRoute(id: c.id, title: c.title)) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(c.title).foregroundStyle(Theme.text).lineLimit(1)
                                if c.running == true {
                                    Spacer()
                                    ProgressView().scaleEffect(0.7)
                                }
                            }
                            Text(Date(timeIntervalSince1970: c.updated), style: .relative)
                                .font(.caption).foregroundStyle(Theme.faint)
                        }
                        .padding(.vertical, 2)
                    }
                    .listRowBackground(Theme.bg)
                }
                .onDelete { idx in
                    let targets = idx.map { app.chats[$0] }
                    Task { for t in targets { await app.delete(t) } }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("Mystic")
            .refreshable { await app.refreshChats() }
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Menu {
                        Text("已连接：\(app.hostLabel)")
                        Button("换一台电脑", role: .destructive) { app.disconnect() }
                    } label: {
                        Image(systemName: "desktopcomputer")
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { path.append(ChatRoute(id: nil, title: nil)) } label: {
                        Image(systemName: "square.and.pencil")
                    }
                }
            }
            .navigationDestination(for: ChatRoute.self) { r in
                if let api = app.api {
                    ChatView(model: ChatModel(app: app, api: api, chatId: r.id, title: r.title))
                }
            }
            .task {
                while !Task.isCancelled {
                    if path.isEmpty { await app.refreshChats() }
                    try? await Task.sleep(nanoseconds: 4_000_000_000)
                }
            }
        }
    }
}
