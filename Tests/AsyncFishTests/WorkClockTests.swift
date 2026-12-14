import AppKit
import Testing
@testable import AsyncFish

@MainActor
struct WorkClockTests {
    let first = Turn(file: "private/path/a", id: "a")
    let second = Turn(file: "b", id: "b")
    let root: URL
    var file: URL { root.appendingPathComponent("shifts.json") }

    init() throws { root = try makeDirectory() }

    private func time(_ seconds: Double) -> Date {
        Date(timeIntervalSince1970: 1_800_000_000 + seconds)
    }

    @Test func independentIntervalsAndFrozenResult() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let clock = WorkClock(file: file)
        clock.setConnected(true, at: time(0))
        clock.start(at: time(10))
        clock.receive([.started(first)], at: time(20))
        clock.setWindowOpen(true, at: time(25))
        clock.setWindowOpen(true, at: time(26))
        clock.setWindowOpen(false, at: time(45))
        clock.receive([.ended(first)], at: time(60))
        clock.finish(at: time(70))
        clock.finish(at: time(100))
        #expect(clock.history.count == 1)
        #expect(clock.history.first?.times == Durations(total: 60, fishing: 20, working: 20))
        #expect(clock.current(at: time(120)) == nil)
        let stored = try String(contentsOf: file, encoding: .utf8)
        #expect(!stored.contains(first.file))
    }

    @Test func simultaneousAndSupersededTurns() {
        defer { try? FileManager.default.removeItem(at: root) }
        let clock = WorkClock(file: file)
        clock.setConnected(true, at: time(0))
        clock.receive([.started(first)], at: time(1))
        clock.start(at: time(5))
        clock.receive([.started(second)], at: time(15))
        let replacement = Turn(file: first.file, id: "replacement")
        clock.receive([.started(replacement), .ended(first)], at: time(18))
        clock.receive([.ended(second)], at: time(20))
        clock.receive([.fileRemoved(first.file)], at: time(25))
        clock.finish(at: time(30))
        #expect(clock.history.first?.times == Durations(total: 25, fishing: 0, working: 5))
    }

    @Test func overlapAndBoundaries() {
        defer { try? FileManager.default.removeItem(at: root) }
        let clock = WorkClock(file: file)
        clock.setConnected(true, at: time(0))
        clock.setWindowOpen(true, at: time(2))
        clock.start(at: time(5))
        clock.start(at: time(8))
        clock.checkpoint(at: time(12))
        clock.finish(at: time(15))
        clock.setWindowOpen(false, at: time(20))
        #expect(clock.history.first?.times == Durations(total: 10, fishing: 10, working: 10))
    }

    @Test func restoresShiftAndProjectsWithoutCountingOfflineTimeAsWork() {
        defer { try? FileManager.default.removeItem(at: root) }
        let clock = WorkClock(file: file)
        clock.selectProject("  项目 A  ")
        clock.setConnected(true, at: time(0))
        clock.start(at: time(0))
        clock.selectProject("不能中途更名")
        clock.setConnected(false, at: time(20))
        let next = WorkClock(file: file, now: time(50))
        #expect(next.running)
        next.setConnected(true, at: time(50))
        next.finish(at: time(55))
        #expect(next.history.first?.times == Durations(total: 55, fishing: 0, working: 25))
        next.selectProject("项目 B")
        next.start(at: time(56))
        next.finish(at: time(58))
        let loaded = WorkClock(file: file)
        #expect(loaded.projects == ["项目 B", "项目 A"])
        #expect(loaded.history.map(\.times.total) == [2, 55])
        #expect(!loaded.running)
    }

    @Test func codexExitClearsBusyState() {
        defer { try? FileManager.default.removeItem(at: root) }
        let clock = WorkClock(file: file)
        clock.setConnected(true, at: time(0))
        clock.start(at: time(0))
        clock.receive([.started(first)], at: time(3))
        clock.codexExited(at: time(5))
        #expect(clock.current(at: time(9))?.times.working == 7)
        #expect(clock.current(at: time(11))?.times.working == 9)
    }

    @Test func damagedJournalIsNotOverwritten() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let bytes = Data("bad-json".utf8)
        try bytes.write(to: file)
        let clock = WorkClock(file: file)
        clock.start()
        #expect(clock.readFailed && !clock.running)
        #expect(try Data(contentsOf: file) == bytes)
    }

    @Test func displaysLongShifts() {
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(Durations.time(100 * 3600 + 65.4) == "100:01:05")
        #expect(Durations().ratio == 0)
    }

    @Test func menuCommandsAndCardSize() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        _ = NSApplication.shared
        let clock = WorkClock(file: file)
        let controls = WorkMenu(clock: clock)
        let menu = NSMenu()
        menu.autoenablesItems = false
        controls.install(in: menu)
        let card = try #require(menu.items.first?.view)
        #expect(card.frame.width >= 330 && card.frame.height >= 100)
        let start = try #require(menu.item(withTitle: "开始上班"))
        #expect(NSApp.sendAction(try #require(start.action), to: start.target, from: start))
        #expect(clock.running)
        #expect(menu.item(withTitle: "选择项目")?.isEnabled == false)
        let stop = try #require(menu.item(withTitle: "愉快下班"))
        #expect(NSApp.sendAction(try #require(stop.action), to: stop.target, from: stop))
        #expect(!clock.running)
        #expect(clock.history.count == 1)
        #expect(menu.item(withTitle: "工时统计") != nil)
    }
}
