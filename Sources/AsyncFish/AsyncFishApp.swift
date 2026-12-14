import AppKit

@main
@MainActor
final class AsyncFishApp: NSObject, NSApplicationDelegate {
    static func main() {
        let app = NSApplication.shared
        let delegate = AsyncFishApp()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }

    private let defaults = UserDefaults.standard
    private let menu = NSMenu()
    private let delayMenu = NSMenu()
    private let status = NSMenuItem()
    private let toggle = NSMenuItem()
    private let foreground = NSMenuItem()
    private let action = NSMenuItem()
    private let retry = NSMenuItem()
    private var item: NSStatusItem!
    private var workMenu: WorkMenu!
    private var clock: WorkClock { workMenu.clock }
    private var monitor: CodexMonitor?
    private var controller: BreakController!
    private var failed = false
    private var generation = 0
    private var enabled: Bool { defaults.bool(forKey: "enabled") }

    func applicationDidFinishLaunching(_ notification: Notification) {
        defaults.register(defaults: ["enabled": true, "delay": 5, "foregroundOnly": true])
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let browser = DouyinController(profile: support.appendingPathComponent("AsyncFish/Chrome"))
        controller = BreakController(browser: browser)
        controller.delay = defaults.integer(forKey: "delay")
        controller.foregroundOnly = defaults.bool(forKey: "foregroundOnly")
        workMenu = WorkMenu(clock: WorkClock(file: support.appendingPathComponent("AsyncFish/shifts.json")))
        workMenu.onPreview = { [weak self] in self?.previewOrEnd() }
        workMenu.onShiftChange = { [weak self] in self?.syncMonitoring() }
        controller.onWindowChange = { [weak self] open in self?.clock.setWindowOpen(open) }
        buildMenu()
        controller.onChange = { [weak self] in self?.refresh() }
        let center = NSWorkspace.shared.notificationCenter
        for notification in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            center.addObserver(self, selector: #selector(suspendBreak(_:)), name: notification, object: nil)
        }
        center.addObserver(self, selector: #selector(appExited(_:)),
                           name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        let timer = Timer(timeInterval: 30, target: self, selector: #selector(checkpoint(_:)),
                          userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
        restartMonitor()
        workMenu.showHistory()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        workMenu?.showHistory()
        return false
    }

    @objc private func checkpoint(_ timer: Timer) {
        let previous = clock.writeFailed
        clock.checkpoint()
        if clock.writeFailed != previous { workMenu.refresh() }
    }

    @objc private func appExited(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.bundleIdentifier == BreakController.codexID else { return }
        clock.codexExited()
        if !controller.previewing { controller.finish(restoreFocus: false) }
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.finish(restoreFocus: false)
        clock.setConnected(false)
        clock.checkpoint()
        monitor?.stop()
    }

    @objc private func suspendBreak(_ notification: Notification) {
        controller.finish(restoreFocus: false)
    }

    // 暂停自动开窗时，正在计时的班次仍需要任务事件。
    private func syncMonitoring() {
        if (enabled || clock.running) != (monitor != nil) || failed {
            restartMonitor()
        } else {
            refresh()
        }
    }

    @objc private func restartMonitor() {
        clock.setConnected(false)
        generation += 1
        let expected = generation
        monitor?.stop()
        monitor = nil
        failed = false
        controller.finish()
        guard enabled || clock.running else { return }
        let home = ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
        let watcher = CodexMonitor(root: home.appendingPathComponent("sessions")) { [weak self] update in
            DispatchQueue.main.async {
                guard let self, expected == self.generation else { return }
                switch update {
                case .events(let events):
                    self.clock.receive(events)
                    if self.enabled { self.controller.receive(events) }
                case .failed:
                    self.clock.setConnected(false)
                    self.failed = true
                    self.generation += 1
                    self.monitor?.stop()
                    self.controller.finish()
                }
            }
        }
        do {
            try watcher.start()
            monitor = watcher
            clock.setConnected(true)
        } catch {
            failed = true
        }
        refresh()
    }

    private func buildMenu() {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.menu = menu
        menu.autoenablesItems = false
        workMenu.install(in: menu)
        menu.addItem(.separator())
        status.isEnabled = false
        menu.addItem(status)
        add(toggle, title: "自动摸鱼", action: #selector(toggleMonitoring))
        add(foreground, title: "仅在 Codex 位于前台时打开", action: #selector(toggleForeground))
        let delay = menu.addItem(withTitle: "开启延迟", action: nil, keyEquivalent: "")
        delay.submenu = delayMenu
        for seconds in [0, 5, 10, 30, 60] {
            let option = delayMenu.addItem(withTitle: seconds == 0 ? "立即" : "\(seconds) 秒",
                                           action: #selector(changeDelay(_:)), keyEquivalent: "")
            option.target = self
            option.tag = seconds
        }
        menu.addItem(.separator())
        add(action, title: "", action: #selector(previewOrEnd))
        add(retry, title: "重新连接 Codex 日志", action: #selector(restartMonitor))
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 AsyncFish", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q").target = NSApp
    }

    private func add(_ item: NSMenuItem, title: String, action: Selector) {
        item.title = title
        item.action = action
        item.target = self
        menu.addItem(item)
    }

    private func refresh() {
        toggle.state = enabled ? .on : .off
        foreground.state = controller.foregroundOnly ? .on : .off
        for item in delayMenu.items { item.state = controller.delay == item.tag ? .on : .off }
        retry.isHidden = !failed
        let symbol: String
        switch controller.phase {
        case .idle:
            symbol = enabled && !failed ? "fish" : "pause.circle"
            let idle = failed ? "无法读取 ~/.codex/sessions" : (enabled ? "等待下一轮 Codex 任务" : "已暂停自动摸鱼")
            status.title = controller.message ?? idle
            action.title = "试开抖音 10 秒"
        case .pending:
            symbol = "hourglass"
            status.title = "Codex 正在运行 · 等待打开"
            action.title = "跳过本轮"
        case .watching:
            symbol = "fish.fill"
            status.title = controller.previewing ? "试用中 · 10 秒后关闭" : "摸鱼中 · 等待任务结束"
            action.title = "关闭本次抖音"
        }
        workMenu.previewTitle = action.title
        workMenu.status = status.title
        item.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "AsyncFish")
        item.button?.toolTip = "AsyncFish · " + (clock.running ? "计时中 · " : "") + status.title
    }

    @objc private func toggleMonitoring() {
        defaults.set(!enabled, forKey: "enabled")
        if !enabled { controller.finish() }
        syncMonitoring()
    }

    @objc private func toggleForeground() {
        controller.foregroundOnly.toggle()
        defaults.set(controller.foregroundOnly, forKey: "foregroundOnly")
        refresh()
    }

    @objc private func changeDelay(_ sender: NSMenuItem) {
        controller.delay = sender.tag
        defaults.set(sender.tag, forKey: "delay")
        refresh()
    }

    @objc private func previewOrEnd() {
        if controller.phase == .idle { controller.preview() }
        else { controller.finish() }
    }
}
