import Foundation

extension URL {
    /// FSEvents 和目录枚举使用 /private/var，Foundation 有时会缩写为 /var。
    var physicalURL: URL {
        guard let resolved = realpath(path, nil) else { return self }
        defer { free(resolved) }
        return URL(fileURLWithPath: String(cString: resolved))
    }
}

/// 只看事件信封，忽略消息、工具参数和终端输出。
private struct Envelope: Decodable {
    let type: String
    let payload: Payload

    struct Payload: Decodable {
        let type: String
        let turn_id: String
        let root_turn_id: String?
        let started_at: Double?
        let turn_attribution: Attribution?
    }

    struct Attribution: Decodable {
        let turn_trigger: String?
        let parent_turn_id: String?
    }

    func event(in file: String, since: TimeInterval) -> SessionEvent? {
        guard type == "event_msg", !payload.turn_id.isEmpty else { return nil }
        let turn = Turn(file: file, id: payload.turn_id)
        switch payload.type {
        case "task_started":
            // 只跟随用户发起的主任务，排除定时心跳、自动续跑和子 Agent。
            let attribution = payload.turn_attribution
            guard payload.root_turn_id == nil || payload.root_turn_id == turn.id,
                  attribution?.parent_turn_id == nil,
                  let trigger = attribution?.turn_trigger,
                  ["composer", "queue", "plan_implementation", "resume_interrupted_task"].contains(trigger)
            else { return nil }
            if let start = payload.started_at, start < since.rounded(.down) { return nil }
            return .started(turn)
        case "task_complete", "turn_aborted", "task_failed":
            return .ended(turn)
        default:
            return nil
        }
    }
}

private struct Cursor {
    let inode: UInt64
    var offset: UInt64
    var partial = Data()
    var skipping = false

    // 图像和工具输出可能是数十 MB 的单行，限制每个未完成行占用的内存。
    mutating func consume(_ bytes: Data, onLine: (Data) -> Void) {
        var rest = bytes[...]
        while !rest.isEmpty {
            let newline = rest.firstIndex(of: 10)
            let part = rest[..<(newline ?? rest.endIndex)]
            if partial.count + part.count > 4 * 1024 * 1024 {
                partial = Data()
                skipping = true
            }
            if !skipping { partial.append(part) }
            guard let newline else { return }
            if !skipping, !partial.isEmpty { onLine(partial) }
            partial = Data()
            skipping = false
            rest = rest[(newline + 1)...]
        }
    }
}

struct RolloutReader {
    let root: URL
    private var cursors: [String: Cursor] = [:]
    private let since: TimeInterval
    private let decoder = JSONDecoder()
    private let eventMarker = Data("event_msg".utf8)

    init(root: URL, since: Date = Date()) {
        self.root = root.physicalURL
        self.since = since.timeIntervalSince1970
    }

    /// 启动时只记录旧文件长度，不回放历史任务。
    mutating func scan(initial: Bool) throws -> [SessionEvent] {
        var error: Error?
        guard let files = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles],
            errorHandler: { _, failure in error = failure; return false }
        ) else { throw CocoaError(.fileReadNoPermission) }
        var seen = Set<String>()
        var events = [SessionEvent]()
        for case let file as URL in files where file.pathExtension == "jsonl" {
            let path = file.path
            seen.insert(path)
            events += try update(path, initial: initial)
        }
        if let error { throw error }
        for path in Set(cursors.keys).subtracting(seen) {
            cursors[path] = nil
            events.append(.fileRemoved(path))
        }
        return events
    }

    // 长期开着的追加写入句柄可能直到 close 才触发 FSEvents。
    // 先只读文件属性，有变化的文件再沿用同一游标增量读取。
    mutating func checkAppends() throws -> [SessionEvent] {
        var changed: [String] = []
        for (path, cursor) in cursors {
            var info = stat()
            if lstat(path, &info) != 0 || info.st_ino != cursor.inode || info.st_size != cursor.offset {
                changed.append(path)
            }
        }
        return try changed.flatMap { try update($0) }
    }

    mutating func update(_ path: String, initial: Bool = false) throws -> [SessionEvent] {
        guard path.hasSuffix(".jsonl"), path.hasPrefix(root.path + "/") else { return [] }
        let attrs: [FileAttributeKey: Any]
        do {
            attrs = try FileManager.default.attributesOfItem(atPath: path)
        } catch CocoaError.fileReadNoSuchFile {
            cursors[path] = nil
            return [.fileRemoved(path)]
        }
        guard attrs[.type] as? FileAttributeType == .typeRegular,
              let inode = attrs[.systemFileNumber] as? UInt64,
              let size = attrs[.size] as? UInt64 else { return [] }
        var events = [SessionEvent]()
        var cursor = cursors[path] ?? Cursor(inode: inode, offset: initial ? size : 0)
        if cursor.inode != inode || size < cursor.offset {
            events.append(.fileRemoved(path))
            cursor = Cursor(inode: inode, offset: 0)
        }
        if size > cursor.offset {
            let file = try FileHandle(forReadingFrom: URL(fileURLWithPath: path))
            defer { try? file.close() }
            try file.seek(toOffset: cursor.offset)
            while cursor.offset < size {
                let count = min(128 * 1024, Int(size - cursor.offset))
                guard let bytes = try file.read(upToCount: count), !bytes.isEmpty else { break }
                cursor.offset += UInt64(bytes.count)
                cursor.consume(bytes) { line in
                    guard line.prefix(512).range(of: eventMarker) != nil,
                          let envelope = try? decoder.decode(Envelope.self, from: line),
                          let event = envelope.event(in: path, since: since) else { return }
                    events.append(event)
                }
            }
        }
        cursors[path] = cursor
        return events
    }
}
