import Foundation

/// 任意 JSON 值（步骤参数、用量这类结构不固定的字段用它接）。
enum JSON: Decodable, Hashable {
    case string(String), number(Double), bool(Bool), array([JSON]), object([String: JSON]), null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSON].self) { self = .array(v) }
        else if let v = try? c.decode([String: JSON].self) { self = .object(v) }
        else { self = .null }
    }

    subscript(key: String) -> JSON? {
        if case .object(let o) = self { return o[key] }
        return nil
    }
    var string: String? {
        switch self {
        case .string(let s): return s
        case .number(let n): return n == n.rounded() ? String(Int(n)) : String(n)
        case .bool(let b): return b ? "true" : "false"
        default: return nil
        }
    }
    var number: Double? {
        switch self {
        case .number(let n): return n
        case .string(let s): return Double(s)
        default: return nil
        }
    }
    var bool: Bool {
        switch self {
        case .bool(let b): return b
        case .number(let n): return n != 0
        case .string(let s): return !s.isEmpty
        default: return false
        }
    }
}

struct ChatSummary: Decodable, Identifiable, Hashable {
    let id: String
    var title: String
    var updated: Double
    var running: Bool?
}

struct Step: Decodable, Hashable {
    var desc: String?
    var action: String?
    var status: String?
    var output: String?
    var danger: Bool?
    var params: JSON?
}

struct Option: Decodable, Hashable {
    var program: String
    var label: String
}

struct Item: Decodable, Identifiable, Hashable {
    let id: String
    let type: String
    var text: String?
    var steps: [Step]?
    var prompt: String?
    var options: [Option]?
    var confirm: Bool?
    var picked: String?
    var hasPicked: Bool
    var local: Bool?
    var seconds: Double?
    var usage: JSON?
    var model: String?
    var streaming: Bool?   // 电脑那边还在边想边出字

    enum K: String, CodingKey {
        case id, type, text, steps, prompt, options, confirm, picked, local, seconds, usage, model, streaming
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? UUID().uuidString
        type = (try? c.decode(String.self, forKey: .type)) ?? "?"
        text = try? c.decode(String.self, forKey: .text)
        steps = try? c.decode([Step].self, forKey: .steps)
        prompt = try? c.decode(String.self, forKey: .prompt)
        options = try? c.decode([Option].self, forKey: .options)
        confirm = try? c.decode(Bool.self, forKey: .confirm)
        // picked：没有这个字段 = 还没选；"" = 选了取消；其它 = 选了这个
        if c.contains(.picked), let p = try? c.decode(String.self, forKey: .picked) {
            picked = p; hasPicked = true
        } else {
            picked = nil; hasPicked = false
        }
        local = try? c.decode(Bool.self, forKey: .local)
        seconds = try? c.decode(Double.self, forKey: .seconds)
        usage = try? c.decode(JSON.self, forKey: .usage)
        model = try? c.decode(String.self, forKey: .model)
        streaming = try? c.decode(Bool.self, forKey: .streaming)
    }
}

struct ChatDetail: Decodable {
    var same: Bool?
    var id: String?
    var title: String?
    var items: [Item]?
    var running: Bool?
    var acting: Bool?
    var thinking: String?
    var version: Int?
    var live: [String]?

    enum K: String, CodingKey { case same, id, title, items, running, acting, thinking, version, live }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        same = try? c.decode(Bool.self, forKey: .same)
        id = try? c.decode(String.self, forKey: .id)
        title = try? c.decode(String.self, forKey: .title)
        items = try? c.decode([Item].self, forKey: .items)
        running = try? c.decode(Bool.self, forKey: .running)
        acting = try? c.decode(Bool.self, forKey: .acting)
        thinking = try? c.decode(String.self, forKey: .thinking)
        version = try? c.decode(Int.self, forKey: .version)
        if let arr = try? c.decode([JSON].self, forKey: .live) {
            live = arr.compactMap { $0.string ?? $0["text"]?.string }
        }
    }
}
