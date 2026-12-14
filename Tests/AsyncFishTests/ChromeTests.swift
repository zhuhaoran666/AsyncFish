import AppKit
import Testing
@testable import AsyncFish

/// 需桌面会话、Codex 和 Chrome。仅在显式开启时访问抖音，不使用日常浏览器配置。
@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["ASYNCFISH_LIVE"] == "1"))
func liveChromeRoundTrip() async throws {
    _ = NSApplication.shared
    let oldBrowsers = NSRunningApplication.runningApplications(withBundleIdentifier: "com.google.Chrome")
    let root = try makeDirectory()
    let sessions = root.appendingPathComponent("sessions")
    try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
    let browser = DouyinController(profile: root.appendingPathComponent("Chrome"))
    let controller = BreakController(browser: browser)
    let clock = WorkClock(file: root.appendingPathComponent("test-shifts.json"))
    clock.setConnected(true)
    clock.start()
    controller.onWindowChange = { open in clock.setWindowOpen(open) }
    controller.foregroundOnly = false
    controller.delay = 1
    let monitor = CodexMonitor(root: sessions) { update in
        if case .events(let events) = update {
            DispatchQueue.main.async {
                clock.receive(events)
                controller.receive(events)
            }
        }
    }
    try monitor.start()
    defer {
        monitor.stop()
        controller.finish()
        if browser.runningPID == nil { try? FileManager.default.removeItem(at: root) }
    }
    let file = sessions.appendingPathComponent("rollout.jsonl")
    try Data(event("task_started").utf8).write(to: file)
    try await waitUntil(seconds: 20) { browser.hasWindow() == true || controller.message != nil }
    try #require(controller.message == nil, Comment(rawValue: controller.message ?? ""))
    let pid = try #require(browser.runningPID)
    #expect(!oldBrowsers.map(\.processIdentifier).contains(pid))
    try append(event("task_complete", id: "unrelated"), to: file)
    try await Task.sleep(for: .seconds(2))
    #expect(browser.runningPID == pid)
    #expect(browser.hasWindow() == true)
    let ownsFocus = browser.isFrontmost
    print("专用窗口已出现，位于前台：\(ownsFocus)")
    try append(event("task_complete"), to: file)
    try await waitUntil { controller.phase == .idle && browser.runningPID == nil }
    if ownsFocus {
        try await waitUntil { NSWorkspace.shared.frontmostApplication?.bundleIdentifier == BreakController.codexID }
    }
    #expect(oldBrowsers.allSatisfy { !$0.isTerminated })
    try await Task.sleep(for: .milliseconds(500))
    clock.finish()
    let result = try #require(clock.history.first?.times)
    print("临时班次（秒） 总计 \(result.total)，抖音 \(result.fishing)，工作 \(result.working)")
    #expect(result.fishing > 1)
    #expect(result.working >= 0.45)
    #expect(result.total - result.fishing - result.working >= 0.95)
}

@MainActor
@Test func rejectsAnExistingProfileOwner() throws {
    let root = try makeDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createSymbolicLink(
        atPath: root.appendingPathComponent("SingletonLock").path,
        withDestinationPath: "test-\(ProcessInfo.processInfo.processIdentifier)"
    )
    let browser = DouyinController(profile: root)
    defer { browser.close() }
    do {
        try browser.open()
        Issue.record("不应接管其他进程正在使用的用户目录")
    } catch DouyinController.LaunchError.profileBusy { }
    #expect(browser.runningPID == nil)
}

@MainActor
@Test func skipsWholeBatchAndCancelsBeforeTheDelay() async throws {
    let root = try makeDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let browser = DouyinController(profile: root)
    let controller = BreakController(browser: browser)
    defer { controller.finish() }
    let turn = Turn(file: "a", id: "1")
    controller.delay = 0
    controller.receive([.started(turn), .ended(turn)])
    #expect(controller.phase == .idle)
    controller.receive([.started(turn)])
    #expect(controller.phase == .pending(turn))
    controller.finish()
    try await Task.sleep(for: .milliseconds(100))
    #expect(controller.phase == .idle)
    #expect(browser.runningPID == nil)
}
