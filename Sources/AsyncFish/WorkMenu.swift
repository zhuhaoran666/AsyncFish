import AppKit
import SwiftUI

@MainActor @Observable
final class WorkMenu: NSObject {
    let clock: WorkClock
    var onShiftChange: (() -> Void)?
    var onPreview: (() -> Void)?
    var previewTitle = "试开抖音 10 秒"
    var status = "等待下一轮 Codex 任务"
    private let shift = NSMenuItem()
    private let projects = NSMenuItem()
    private let warning = NSMenuItem()
    private var window: NSWindow?

    init(clock: WorkClock) { self.clock = clock }

    func install(in menu: NSMenu) {
        let card = NSMenuItem()
        let view = NSHostingView(rootView: MenuClock(clock: clock))
        view.setFrameSize(view.fittingSize)
        card.view = view
        menu.addItem(card)
        warning.isEnabled = false
        menu.addItem(warning)
        shift.target = self
        shift.action = #selector(toggleShift)
        menu.addItem(shift)
        projects.title = "选择项目"
        projects.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
        menu.addItem(projects)
        let history = menu.addItem(withTitle: "工时统计", action: #selector(showHistory), keyEquivalent: "")
        history.image = NSImage(systemSymbolName: "chart.bar", accessibilityDescription: nil)
        history.target = self
        refresh()
    }

    func refresh() {
        shift.title = clock.running ? "愉快下班" : "开始上班"
        shift.image = NSImage(systemSymbolName: clock.running ? "sunset.fill" : "sunrise.fill", accessibilityDescription: nil)
        shift.isEnabled = !clock.readFailed
        projects.isEnabled = !clock.running && !clock.readFailed
        warning.isHidden = !clock.readFailed && !clock.writeFailed
        warning.title = clock.readFailed ? "记录读取失败，原文件已保留" : "记录保存失败，请检查磁盘"
        guard projects.isEnabled else { return }
        let submenu = NSMenu()
        for project in clock.projects {
            let option = submenu.addItem(withTitle: project, action: #selector(selectProject(_:)), keyEquivalent: "")
            option.target = self
            option.state = project == clock.project ? .on : .off
        }
        submenu.addItem(.separator())
        submenu.addItem(withTitle: "新建项目…", action: #selector(newProject), keyEquivalent: "").target = self
        projects.submenu = submenu
    }

    @objc func toggleShift() {
        if clock.running { clock.finish() } else { clock.start() }
        refresh()
        onShiftChange?()
    }

    @objc private func selectProject(_ sender: NSMenuItem) {
        clock.selectProject(sender.title)
        refresh()
    }

    @objc func newProject() {
        let alert = NSAlert()
        alert.messageText = "新建项目"
        alert.informativeText = "输入项目名称。相同名称的工时会合并统计。"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = "项目名称"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: "确定")
        alert.addButton(withTitle: "取消")
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        clock.selectProject(field.stringValue)
        refresh()
    }

    @objc func showHistory() {
        if window == nil {
            let history = NSWindow(contentViewController: NSHostingController(rootView: HistoryView(clock: clock, controls: self)))
            history.title = "AsyncFish · 工时统计"
            history.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            history.isReleasedWhenClosed = false
            history.setContentSize(NSSize(width: 660, height: 565))
            history.center()
            window = history
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}
