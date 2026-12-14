import Foundation
import Testing
@testable import AsyncFish

func makeDirectory() throws -> URL {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return root.physicalURL
}

func event(_ type: String, id: String = "1", trigger: String = "composer", root: String? = nil) -> String {
    """
    {"timestamp":"2026-12-14T02:31:56Z","ordinal":1,"type":"event_msg","payload":{"type":"\(type)","turn_attribution":{"turn_trigger":"\(trigger)"},"turn_id":"\(id)","root_turn_id":"\(root ?? id)"}}

    """
}

func append(_ text: String, to url: URL) throws {
    let handle = try FileHandle(forWritingTo: url)
    defer { try? handle.close() }
    try handle.seekToEnd()
    try handle.write(contentsOf: Data(text.utf8))
}

@Test func skipsHistoryAndReadsSplitLinesOnce() throws {
    let root = try makeDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("a.jsonl")
    try Data(event("task_started", id: "old").utf8).write(to: file)
    var reader = RolloutReader(root: root)
    let history = try reader.scan(initial: true)
    #expect(history.isEmpty)
    let turn = Turn(file: file.path, id: "1")
    let start = event("task_started")
    try append(String(start.prefix(30)), to: file)
    let partial = try reader.update(file.path)
    #expect(partial.isEmpty)
    try append(String(start.dropFirst(30)) + event("turn_aborted"), to: file)
    let events = try reader.update(file.path)
    #expect(events == [.started(turn), .ended(turn)])
    let again = try reader.scan(initial: false)
    #expect(again.isEmpty)
    try FileManager.default.removeItem(at: file)
    let removed = try reader.update(file.path)
    #expect(removed == [.fileRemoved(file.path)])
}

@Test func rejectsBackgroundTasksSubagentsAndEmbeddedEvents() throws {
    let root = try makeDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("b.jsonl")
    let log = event("task_started", trigger: "automation_heartbeat_scheduled")
        + event("task_started", trigger: "goal")
        + event("task_started", root: "parent")
        + event("task_started").replacingOccurrences(of: "event_msg", with: "response_item")
        + event("task_started").replacingOccurrences(of: "\"root_turn_id\"", with: "\"started_at\":1,\"root_turn_id\"")
        + "invalid\n" + String(repeating: "x", count: 5_000_000) + "\n"
        + event("task_started", id: "real", trigger: "queue")
        + event("task_complete", id: "real")
    try Data(log.utf8).write(to: file)
    var reader = RolloutReader(root: root)
    let events = try reader.scan(initial: false)
    let turn = Turn(file: file.path, id: "real")
    #expect(events == [.started(turn), .ended(turn)])
}

@Test func handlesFileReplacement() throws {
    let root = try makeDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("c.jsonl")
    var reader = RolloutReader(root: root)
    try Data(event("task_started").utf8).write(to: file)
    _ = try reader.update(file.path)
    try Data(event("task_started", id: "new").utf8).write(to: file, options: .atomic)
    let changed = try reader.update(file.path)
    #expect(changed == [.fileRemoved(file.path), .started(Turn(file: file.path, id: "new"))])
}

@MainActor
func waitUntil(seconds: Int = 5, _ ready: () -> Bool) async throws {
    let deadline = ContinuousClock.now + .seconds(seconds)
    while !ready() && ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(80))
    }
    try #require(ready())
}

@MainActor
@Test func fileEventsDetectNewNestedSessionAndAppend() async throws {
    let root = try makeDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let (stream, continuation) = AsyncStream<CodexMonitor.Update>.makeStream()
    let monitor = CodexMonitor(root: root) { continuation.yield($0) }
    try monitor.start()
    defer { monitor.stop(); continuation.finish() }
    var received: [SessionEvent] = []
    let task = Task {
        for await update in stream {
            if case .events(let items) = update { received += items }
            else { Issue.record("FSEvents 读取失败") }
        }
    }
    defer { task.cancel() }
    let nested = root.appendingPathComponent("2026/12/14")
    try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
    let file = nested.appendingPathComponent("rollout.jsonl")
    let turn = Turn(file: file.path, id: "1")
    try Data(event("task_started").utf8).write(to: file)
    try await waitUntil { received == [.started(turn)] }
    try append(event("task_complete"), to: file)
    try await waitUntil { received == [.started(turn), .ended(turn)] }
}

@Test func missingSessionsDirectoryReportsFailure() throws {
    let root = try makeDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let monitor = CodexMonitor(root: root.appendingPathComponent("missing")) { _ in }
    defer { monitor.stop() }
    #expect(throws: (any Error).self) { try monitor.start() }
}

@MainActor
@Test func followsExistingFileWhileCodexKeepsWriterOpen() async throws {
    let root = try makeDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("rollout-existing.jsonl")
    try Data("history\n".utf8).write(to: file)
    let writer = try FileHandle(forWritingTo: file)
    defer { try? writer.close() }
    try writer.seekToEnd()
    try writer.write(contentsOf: Data("existing open writer\n".utf8))
    let (stream, continuation) = AsyncStream<CodexMonitor.Update>.makeStream()
    let monitor = CodexMonitor(root: root) { continuation.yield($0) }
    try monitor.start()
    defer { monitor.stop(); continuation.finish() }
    var received: [SessionEvent] = []
    let task = Task {
        for await update in stream {
            if case .events(let items) = update { received += items }
        }
    }
    defer { task.cancel() }
    let turn = Turn(file: file.path, id: "1")
    try await Task.sleep(for: .milliseconds(450))
    try writer.write(contentsOf: Data(event("task_started").utf8))
    try await waitUntil(seconds: 2) { received == [.started(turn)] }
    try writer.write(contentsOf: Data(event("task_complete").utf8))
    try await waitUntil(seconds: 2) { received == [.started(turn), .ended(turn)] }
}
