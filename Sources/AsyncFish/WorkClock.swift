import Foundation
import Observation

struct Durations: Codable, Equatable {
    var total: TimeInterval = 0
    var fishing: TimeInterval = 0
    var working: TimeInterval = 0

    var ratio: Double { total > 0 ? min(1, fishing / total) : 0 }

    static func + (a: Self, b: Self) -> Self {
        Self(total: a.total + b.total, fishing: a.fishing + b.fishing, working: a.working + b.working)
    }

    static func time(_ interval: TimeInterval) -> String {
        let s = Int(max(0, interval))
        return String(format: "%02d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
    }
}

struct Shift: Codable, Identifiable, Equatable {
    let id: UUID
    let project: String
    let start: Date
    var end: Date?
    var times = Durations()
}

/// 只持久化用户填写的项目名、时间和累计秒数。会话路径与任务 ID 留在内存中。
@MainActor @Observable
final class WorkClock {
    private struct Journal: Codable {
        var project = "默认项目"
        var current: Shift?
        var history: [Shift] = []
    }

    private let file: URL
    private var journal = Journal()
    private var changedAt: Date
    private var activeTurns: [String: String] = [:]
    private var connected = false
    private var windowOpen = false
    private(set) var readFailed = false
    private(set) var writeFailed = false

    var project: String { journal.project }
    var running: Bool { journal.current != nil }
    var history: [Shift] { journal.history }
    var projects: [String] {
        var seen = Set<String>()
        return ([project] + history.map(\.project)).filter { seen.insert($0).inserted }
    }

    init(file: URL, now: Date = .now) {
        self.file = file
        changedAt = now
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        do {
            journal = try JSONDecoder().decode(Journal.self, from: Data(contentsOf: file))
        } catch {
            // 读不到旧记录时不覆盖原始数据。
            readFailed = true
        }
    }

    func selectProject(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !running, !readFailed, !trimmed.isEmpty else { return }
        journal.project = String(trimmed.prefix(64))
        save()
    }

    func start(at now: Date = .now) {
        guard !running, !readFailed else { return }
        changedAt = now
        journal.current = Shift(id: UUID(), project: project, start: now)
        save()
    }

    func finish(at now: Date = .now) {
        guard var shift = current(at: now) else { return }
        shift.end = max(now, shift.start)
        journal.history.insert(shift, at: 0)
        journal.current = nil
        save()
    }

    /// 以事件分段积分，界面刷新不修改计时结果。两个指标互相独立。
    func current(at now: Date) -> Shift? {
        guard var shift = journal.current else { return nil }
        let delta = max(0, now.timeIntervalSince(changedAt))
        shift.times.total = max(0, now.timeIntervalSince(shift.start))
        if windowOpen { shift.times.fishing += delta }
        if connected && activeTurns.isEmpty { shift.times.working += delta }
        return shift
    }

    func setConnected(_ available: Bool, at now: Date = .now) {
        guard available != connected else { return }
        checkpoint(at: now)
        connected = available
        if !available { activeTurns.removeAll() }
    }

    func setWindowOpen(_ open: Bool, at now: Date = .now) {
        guard windowOpen != open else { return }
        checkpoint(at: now)
        windowOpen = open
    }

    // 每份日志只保留最新一轮。不同会话按并集统计，同一秒不会重复计入。
    func receive(_ events: [SessionEvent], at now: Date = .now) {
        guard connected else { return }
        var next = activeTurns
        for event in events {
            switch event {
            case .started(let turn):
                next[turn.file] = turn.id
            case .ended(let turn):
                if next[turn.file] == turn.id { next[turn.file] = nil }
            case .fileRemoved(let file):
                next[file] = nil
            }
        }
        if next.isEmpty != activeTurns.isEmpty { checkpoint(at: now) }
        activeTurns = next
    }

    func codexExited(at now: Date = .now) {
        checkpoint(at: now)
        activeTurns.removeAll()
    }

    func checkpoint(at now: Date = .now) {
        guard let shift = current(at: now) else {
            if writeFailed { save() }
            return
        }
        journal.current = shift
        changedAt = now
        save()
    }

    private func save() {
        guard !readFailed else { return }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(journal).write(to: file, options: .atomic)
            writeFailed = false
        } catch {
            writeFailed = true
        }
    }
}
