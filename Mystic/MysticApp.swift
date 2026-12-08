import SwiftUI

@main
struct MysticApp: App {
    @StateObject private var app = AppModel()

    var body: some Scene {
        WindowGroup {
            Group {
                if app.connected {
                    ChatListView()
                } else {
                    ConnectView()
                }
            }
            .environmentObject(app)
            .tint(Theme.accent)
            .preferredColorScheme(.light)
        }
    }
}

enum Theme {
    static let bg = Color(hex: 0xFAF9F5)
    static let side = Color(hex: 0xF3F1EA)
    static let line = Color(hex: 0xE6E2D6)
    static let text = Color(hex: 0x2B2A26)
    static let muted = Color(hex: 0x807C70)
    static let faint = Color(hex: 0xA9A497)
    static let accent = Color(hex: 0xC96442)
    static let user = Color(hex: 0xEFEBE1)
    static let ok = Color(hex: 0x4F8A5B)
    static let bad = Color(hex: 0xB5452D)
    static let code = Color(hex: 0xF3F1EA)
    static let serif = Font.system(.body, design: .serif)
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

/// 连接页：填电脑地址。
struct ConnectView: View {
    @EnvironmentObject var app: AppModel
    @FocusState private var focused: Bool
    @FocusState private var remoteFocused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                    Text("Mystic")
                        .font(.system(size: 34, weight: .semibold, design: .serif))
                        .foregroundStyle(Theme.text)
                }
                .padding(.top, 40)

                Text("连上家里电脑的 Mystic，用手机让电脑干活。")
                    .foregroundStyle(Theme.muted)

                VStack(alignment: .leading, spacing: 8) {
                    Text("电脑地址").font(.subheadline.weight(.medium)).foregroundStyle(Theme.text)
                    TextField("比如 192.168.1.5:8765", text: $app.serverText)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focused)
                        .submitLabel(.go)
                        .onSubmit { Task { await app.connect() } }
                        .padding(12)
                        .background(Color.white)
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.line))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("户外连接码（在外面用）").font(.subheadline.weight(.medium)).foregroundStyle(Theme.text)
                    TextField("https://…#…", text: $app.remoteText, axis: .vertical)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .lineLimit(1...3)
                        .font(.system(.footnote, design: .monospaced))
                        .focused($remoteFocused)
                        .padding(12)
                        .background(Color.white)
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.line))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    Text("两个都填的话：在家自动走 WiFi，出门自动走云端中转。")
                        .font(.caption).foregroundStyle(Theme.faint)
                }

                if let err = app.connectError {
                    Text(err).font(.footnote).foregroundStyle(Theme.bad)
                }

                Button {
                    focused = false
                    remoteFocused = false
                    Task { await app.connect() }
                } label: {
                    HStack {
                        if app.connecting { ProgressView().tint(.white) }
                        Text(app.connecting ? "正在连接…" : "连接")
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(Theme.accent)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .disabled(app.connecting)

                VStack(alignment: .leading, spacing: 6) {
                    Text("地址在哪看？").font(.subheadline.weight(.medium))
                    Text("电脑地址：在电脑上打开 Mystic，找「手机连接」，里面写着「家里 WiFi」的那个地址就是，手机要和电脑连同一个 WiFi。")
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                    Text("户外连接码：电脑上运行 mystic_bridge.py 后会显示一整行 https://…#…，完整复制过来。它相当于电脑的钥匙，别发给别人。")
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                    Text("第一次连接时 iPhone 会问「允许查找本地网络设备」，要点允许。")
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                }
                .padding(14)
                .background(Theme.side)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .padding(20)
        }
        .background(Theme.bg.ignoresSafeArea())
        .task {
            // 记住过地址的话，打开就自动连
            if !app.autoConnectTried && !(app.serverText.isEmpty && app.remoteText.isEmpty) && !app.connected {
                app.autoConnectTried = true
                await app.connect()
            }
        }
    }
}
