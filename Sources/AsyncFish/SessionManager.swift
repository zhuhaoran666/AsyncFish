import Foundation

struct Turn: Equatable, Sendable {
    let file: String
    let id: String
}

enum SessionEvent: Equatable, Sendable {
    case started(Turn)
    case ended(Turn)
    case fileRemoved(String)
}

/// 计时和窗口都归同一轮任务所有。并发的其他会话不接管窗口。
struct SessionManager {
    enum Phase: Equatable {
        case idle, pending(Turn), watching(Turn)

        var owner: Turn? {
            switch self {
            case .idle: nil
            case let .pending(turn), let .watching(turn): turn
            }
        }
    }

    private(set) var phase = Phase.idle

    mutating func receive(_ event: SessionEvent) {
        switch event {
        case .started(let turn):
            if let owner = phase.owner {
                // 同一文件的新一轮可以替换缺失结束事件的旧轮次。
                guard owner.file == turn.file, owner.id != turn.id else { return }
            }
            phase = .pending(turn)
        case .ended(let turn):
            if phase.owner == turn { reset() }
        case .fileRemoved(let file):
            if phase.owner?.file == file { reset() }
        }
    }

    mutating func delayElapsed(for turn: Turn) -> Bool {
        guard phase == .pending(turn) else { return false }
        phase = .watching(turn)
        return true
    }

    mutating func reset() {
        phase = .idle
    }
}
