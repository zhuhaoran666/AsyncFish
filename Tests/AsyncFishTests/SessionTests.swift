import Testing
@testable import AsyncFish

@Test func shortTurnCancelsDelay() {
    var manager = SessionManager()
    let turn = Turn(file: "a", id: "1")
    manager.receive(.started(turn))
    manager.receive(.ended(turn))
    let opened = manager.delayElapsed(for: turn)
    #expect(!opened)
    #expect(manager.phase == .idle)
}

@Test func parallelTurnCannotTakeOverOrEndAnotherWindow() {
    var manager = SessionManager()
    let a = Turn(file: "a", id: "1")
    let b = Turn(file: "b", id: "2")
    manager.receive(.started(a))
    manager.receive(.started(b))
    let opened = manager.delayElapsed(for: a)
    #expect(opened)
    manager.receive(.started(a))
    manager.receive(.ended(b))
    #expect(manager.phase == .watching(a))
    manager.receive(.ended(a))
    #expect(manager.phase == .idle)
}

@Test func sameThreadRecoversAfterMissingEnd() {
    var manager = SessionManager()
    let first = Turn(file: "a", id: "1")
    let next = Turn(file: "a", id: "2")
    manager.receive(.started(first))
    manager.receive(.started(next))
    let stale = manager.delayElapsed(for: first)
    #expect(!stale)
    manager.receive(.ended(first))
    #expect(manager.phase == .pending(next))
    manager.receive(.fileRemoved("a"))
    #expect(manager.phase == .idle)
}

@Test func manualStopCancelsThePendingLaunch() {
    var manager = SessionManager()
    let turn = Turn(file: "a", id: "1")
    manager.receive(.started(turn))
    manager.reset()
    let stale = manager.delayElapsed(for: turn)
    #expect(!stale)
}
