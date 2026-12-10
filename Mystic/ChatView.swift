import SwiftUI

/// 一个对话：消息、执行步骤卡片、选项/确认卡片、输入框。
struct ChatView: View {
    @StateObject private var model: ChatModel
    @State private var input = ""
    @FocusState private var focused: Bool

    init(model: @autoclosure @escaping () -> ChatModel) {
        _model = StateObject(wrappedValue: model())
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        if model.items.isEmpty && model.chatId == nil {
                            EmptyHint { text in input = text; focused = true }
                        }
                        ForEach(model.items) { it in
                            ItemView(item: it, model: model)
                        }
                        if model.running {
                            ThinkingView(text: model.thinking, live: model.live) {
                                Task { await model.stop() }
                            }
                        }
                        Color.clear.frame(height: 1).id("bottom")
                    }
                    .padding(16)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: model.items.count) { _ in
                    withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
                }
                .onChange(of: model.running) { _ in
                    withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
                }
                .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
            }

            if let err = model.error {
                Text(err)
                    .font(.footnote)
                    .foregroundStyle(Theme.bad)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .background(Theme.bad.opacity(0.08))
            }

            InputBar(text: $input, focused: $focused, busy: model.sending, running: model.running) {
                let t = input
                input = ""
                Task { await model.send(t) }
            } onStop: {
                Task { await model.stop() }
            }
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle(model.title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { model.start() }
        .onDisappear { model.stopPolling() }
    }
}

struct EmptyHint: View {
    let pick: (String) -> Void
    static let samples = ["打开微信", "B站搜原神", "音量调到30", "截个图", "清理一下垃圾"]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("想让电脑做什么？")
                .font(.system(size: 24, weight: .semibold, design: .serif))
                .foregroundStyle(Theme.text)
            Text("说一句话，家里电脑上的 Mystic 就会去做。会删东西、关机这类操作，会先问你。")
                .font(.subheadline).foregroundStyle(Theme.muted)
            FlowRow(Self.samples) { s in
                Button(s) { pick(s) }
                    .font(.subheadline)
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(Theme.side)
                    .foregroundStyle(Theme.text)
                    .clipShape(Capsule())
            }
        }
        .padding(.top, 30)
    }
}

/// 简单的换行排列（iOS 16 没有现成的）。
struct FlowRow<Data: RandomAccessCollection, Content: View>: View where Data.Element: Hashable {
    let data: Data
    let content: (Data.Element) -> Content
    init(_ data: Data, @ViewBuilder content: @escaping (Data.Element) -> Content) {
        self.data = data
        self.content = content
    }
    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(Array(data), id: \.self) { content($0) }
        }
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, maxX: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > width { x = 0; y += rowH + spacing; rowH = 0 }
            x += s.width + spacing
            rowH = max(rowH, s.height)
            maxX = max(maxX, x - spacing)
        }
        return CGSize(width: maxX, height: y + rowH)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowH = max(rowH, s.height)
        }
    }
}

struct InputBar: View {
    @Binding var text: String
    var focused: FocusState<Bool>.Binding
    let busy: Bool
    let running: Bool
    let onSend: () -> Void
    let onStop: () -> Void

    var body: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("让电脑做点什么…", text: $text, axis: .vertical)
                .lineLimit(1...5)
                .focused(focused)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(Color.white)
                .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.line))
                .clipShape(RoundedRectangle(cornerRadius: 20))
            if running {
                Button(action: onStop) {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 15, weight: .bold))
                        .frame(width: 40, height: 40)
                        .background(Theme.text)
                        .foregroundStyle(.white)
                        .clipShape(Circle())
                }
                .accessibilityLabel("停止")
            } else {
                Button(action: onSend) {
                    Group {
                        if busy { ProgressView().tint(.white) }
                        else { Image(systemName: "arrow.up").font(.system(size: 17, weight: .bold)) }
                    }
                    .frame(width: 40, height: 40)
                    .background(canSend ? Theme.accent : Theme.faint)
                    .foregroundStyle(.white)
                    .clipShape(Circle())
                }
                .disabled(!canSend)
                .accessibilityLabel("发送")
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Theme.bg)
        .overlay(Rectangle().fill(Theme.line).frame(height: 0.5), alignment: .top)
    }

    private var canSend: Bool { !busy && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

struct ThinkingView: View {
    let text: String
    let live: [String]
    let onStop: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ProgressView().scaleEffect(0.8)
                Text(text.isEmpty ? "正在执行…" : text)
                    .font(.subheadline).foregroundStyle(Theme.muted)
                Spacer()
                Button("停止", action: onStop).font(.subheadline)
            }
            if !live.isEmpty {
                Text(live.joined(separator: "\n"))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(Theme.code)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
    }
}

// MARK: - 每条内容

struct ItemView: View {
    let item: Item
    @ObservedObject var model: ChatModel

    var body: some View {
        switch item.type {
        case "user":
            HStack {
                Spacer(minLength: 50)
                Text(item.text ?? "")
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Theme.user)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .textSelection(.enabled)
            }
        case "assistant":
            (Text(markdown(item.text ?? "")) + Text(item.streaming == true ? " ▍" : "").foregroundColor(Theme.text.opacity(0.5)))
                .font(Theme.serif)
                .foregroundStyle(Theme.text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        case "error":
            Label(item.text ?? "出错了", systemImage: "exclamationmark.triangle")
                .font(.subheadline)
                .foregroundStyle(Theme.bad)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.bad.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 10))
        case "steps":
            StepsCard(steps: item.steps ?? [], running: model.running, live: model.live)
        case "choices":
            if item.confirm == true {
                ConfirmCard(item: item) { program in Task { await model.choose(item, program: program) } }
            } else {
                ChoicesCard(item: item) { program in Task { await model.choose(item, program: program) } }
            }
        case "usage":
            Text(usageText)
                .font(.caption)
                .foregroundStyle(Theme.faint)
        default:
            EmptyView()
        }
    }

    private var usageText: String {
        let secs = item.seconds.map { "用时 \(fmt($0)) 秒" } ?? ""
        if item.local == true {
            return "✻ \(item.model ?? "Control4.5") 本地决策 · 0 token · \(secs)"
        }
        let u = item.usage
        let total = (u?["input"]?.number ?? 0) + (u?["output"]?.number ?? 0)
        return "✻ 本次用了 \(Int(total)) token · \(secs)"
    }

    private func fmt(_ d: Double) -> String { d == d.rounded() ? String(Int(d)) : String(format: "%.1f", d) }

    private func markdown(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(s)
    }
}

struct StepsCard: View {
    let steps: [Step]
    let running: Bool
    let live: [String]
    @State private var open: Bool? = nil
    @State private var openRows: Set<Int> = []

    private var okCount: Int { steps.filter { $0.status == "ok" }.count }
    private var failCount: Int { steps.filter { $0.status == "fail" }.count }
    private var isRunning: Bool { steps.contains { $0.status == "run" } }

    var body: some View {
        let expanded = open ?? (isRunning || failCount > 0)
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeOut(duration: 0.15)) { open = !expanded }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "gearshape.2").foregroundStyle(Theme.accent)
                    Text(summary).font(.subheadline.weight(.medium)).foregroundStyle(Theme.text)
                    Spacer()
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.caption).foregroundStyle(Theme.faint)
                }
                .padding(12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded {
                Divider().overlay(Theme.line)
                ForEach(Array(steps.enumerated()), id: \.offset) { i, s in
                    StepRow(step: s, live: s.status == "run" ? live : [],
                            open: openRows.contains(i) || s.status == "fail") {
                        if openRows.contains(i) { openRows.remove(i) } else { openRows.insert(i) }
                    }
                    if i < steps.count - 1 { Divider().overlay(Theme.line).padding(.leading, 38) }
                }
            }
        }
        .background(Color.white)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.line))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var summary: String {
        if isRunning { return "正在执行 \(min(okCount + 1, steps.count))/\(steps.count) 步" }
        if failCount > 0 { return "执行了 \(steps.count) 步，\(failCount) 步出错" }
        if okCount == steps.count { return "完成了 \(steps.count) 步" }
        return "共 \(steps.count) 步（完成 \(okCount)）"
    }
}

struct StepRow: View {
    let step: Step
    let live: [String]
    let open: Bool
    let toggle: () -> Void

    var body: some View {
        let detail = !(step.output ?? "").isEmpty || !live.isEmpty
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 10) {
                icon.frame(width: 18, height: 18)
                VStack(alignment: .leading, spacing: 2) {
                    Text(step.desc?.isEmpty == false ? step.desc! : (step.action ?? ""))
                        .font(.subheadline)
                        .foregroundStyle(step.status == "skip" ? Theme.faint : Theme.text)
                    if step.danger == true {
                        Text("危险操作").font(.caption2.weight(.semibold)).foregroundStyle(Theme.bad)
                    }
                }
                Spacer()
                if detail {
                    Image(systemName: open ? "chevron.up" : "chevron.down")
                        .font(.caption2).foregroundStyle(Theme.faint)
                }
            }
            if open && detail {
                Text(live.isEmpty ? (step.output ?? "") : live.joined(separator: "\n"))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(step.status == "fail" ? Theme.bad : Theme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(Theme.code)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .textSelection(.enabled)
                    .lineLimit(40)
                    .padding(.leading, 28)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .contentShape(Rectangle())
        .onTapGesture { if detail { toggle() } }
    }

    @ViewBuilder private var icon: some View {
        switch step.status {
        case "ok": Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.ok)
        case "fail": Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.bad)
        case "run": ProgressView().scaleEffect(0.7)
        case "skip": Image(systemName: "minus.circle").foregroundStyle(Theme.faint)
        default: Image(systemName: "circle").foregroundStyle(Theme.faint)
        }
    }
}

/// 危险操作：先确认。
struct ConfirmCard: View {
    let item: Item
    let choose: (String) -> Void

    var body: some View {
        let what = item.text ?? ""
        if item.hasPicked {
            Label((item.picked ?? "").isEmpty ? "你没有允许：\(what)" : "你允许了：\(what)",
                  systemImage: (item.picked ?? "").isEmpty ? "xmark" : "checkmark")
                .font(.subheadline)
                .foregroundStyle(Theme.muted)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.side)
                .clipShape(RoundedRectangle(cornerRadius: 10))
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Label("需要你确认", systemImage: "exclamationmark.shield.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.bad)
                Text(item.prompt ?? "这件事要先问你一声，确定要做吗？")
                    .foregroundStyle(Theme.text)
                HStack(spacing: 10) {
                    Button { choose("") } label: {
                        Text("不做了").frame(maxWidth: .infinity).padding(.vertical, 10)
                            .background(Theme.side).foregroundStyle(Theme.text)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    Button { choose(item.options?.first?.program ?? "") } label: {
                        Text(item.options?.first?.label ?? "确定，做吧")
                            .frame(maxWidth: .infinity).padding(.vertical, 10)
                            .background(Theme.bad).foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(14)
            .background(Theme.bad.opacity(0.06))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.bad.opacity(0.35)))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
    }
}

/// 听不太懂时给的候选。
struct ChoicesCard: View {
    let item: Item
    let choose: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(item.prompt ?? "是下面哪个？")
                .font(Theme.serif)
                .foregroundStyle(Theme.text)
            ForEach(item.options ?? [], id: \.self) { o in
                Button { choose(o.program) } label: {
                    HStack {
                        Text(o.label).foregroundStyle(Theme.text)
                        Spacer()
                        if item.hasPicked && item.picked == o.program {
                            Image(systemName: "checkmark").foregroundStyle(Theme.accent)
                        }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .background(item.hasPicked && item.picked == o.program ? Theme.user : Color.white)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.line))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .disabled(item.hasPicked)
            }
            if !item.hasPicked && !(item.options ?? []).isEmpty {
                Button("都不是") { choose("") }
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                    .disabled(item.hasPicked)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
