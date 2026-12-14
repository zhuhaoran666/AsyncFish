import AppKit

@MainActor
final class BreakController {
    static let codexID = "com.openai.codex"
    private static let preview = Turn(file: "", id: "preview")
    private let browser: DouyinController
    private var manager = SessionManager()
    private var sessionTask: Task<Void, Never>?
    private var returnTo: NSRunningApplication?
    private(set) var message: String? { didSet { onChange?() } }
    var onChange: (() -> Void)?
    var onWindowChange: ((Bool) -> Void)?
    var delay = 5
    var foregroundOnly = true
    var phase: SessionManager.Phase { manager.phase }
    var previewing: Bool { phase.owner == Self.preview }

    init(browser: DouyinController) {
        self.browser = browser
    }

    func receive(_ events: [SessionEvent]) {
        let previous = phase
        // 同一批里开始又结束的短任务，即使零延迟也不打开窗口。
        for event in events { manager.receive(event) }
        guard phase != previous else { return }
        cancelWindow(restoreFocus: phase == .idle)
        message = nil
        guard case .pending(let turn) = phase else { return }
        let seconds = delay
        sessionTask = Task {
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            guard !Task.isCancelled, manager.delayElapsed(for: turn) else { return }
            let codex = NSRunningApplication.runningApplications(withBundleIdentifier: Self.codexID).first
            guard let codex, !foregroundOnly || codex.isActive else {
                finish(message: "Codex 不在前台，本轮已跳过")
                return
            }
            await showWindow(returnTo: codex)
        }
    }

    func preview() {
        guard phase == .idle else { return }
        manager.receive(.started(Self.preview))
        _ = manager.delayElapsed(for: Self.preview)
        message = nil
        let previous = NSWorkspace.shared.frontmostApplication
        sessionTask = Task {
            guard !Task.isCancelled else { return }
            await showWindow(returnTo: previous)
        }
    }

    func finish(message: String? = nil, restoreFocus: Bool = true) {
        manager.reset()
        cancelWindow(restoreFocus: restoreFocus)
        self.message = message
    }

    private func cancelWindow(restoreFocus: Bool) {
        sessionTask?.cancel()
        sessionTask = nil
        let shouldReturn = restoreFocus && browser.isFrontmost
        onWindowChange?(false)
        browser.close()
        if shouldReturn { returnTo?.activate(options: []) }
        returnTo = nil
    }

    private func showWindow(returnTo app: NSRunningApplication?) async {
        returnTo = app
        let previousPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        do {
            try browser.open()
        } catch {
            finish(message: error.localizedDescription, restoreFocus: false)
            return
        }
        onChange?()
        let launch = ContinuousClock.now
        var appeared: ContinuousClock.Instant?
        var missing = 0
        while !Task.isCancelled {
            do {
                try await Task.sleep(for: .milliseconds(appeared == nil ? 180 : 750))
            } catch { return }
            guard !Task.isCancelled else { return }
            if app?.isTerminated == true {
                finish(restoreFocus: false)
                return
            }
            if browser.runningPID == nil {
                finish(message: appeared == nil ? "Chrome 未能启动，请重试" : nil, restoreFocus: false)
                return
            }
            let visible = browser.hasWindow()
            if let visible { onWindowChange?(visible) }
            if visible == true {
                missing = 0
                if appeared == nil {
                    appeared = .now
                    // Chrome 启动期间若已切换到别的应用，尊重用户的选择。
                    if NSWorkspace.shared.frontmostApplication?.processIdentifier == previousPID {
                        browser.activate()
                    }
                }
            } else if visible == false, appeared != nil {
                missing += 1
                if missing >= 2 {
                    finish(restoreFocus: false)
                    return
                }
            }
            if appeared == nil, launch.duration(to: .now) > .seconds(20) {
                finish(message: "未检测到专用窗口，请重试")
                return
            }
            if previewing, let appeared, appeared.duration(to: .now) >= .seconds(10) {
                finish()
                return
            }
        }
    }
}
