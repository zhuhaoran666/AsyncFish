import CoreServices
import Foundation

/// FSEvents 回调、文件游标和流的启停都由同一串行队列保护。
final class CodexMonitor: @unchecked Sendable {
    enum Update: Sendable {
        case events([SessionEvent])
        case failed
    }

    private let queue = DispatchQueue(label: "AsyncFish.rollouts", qos: .utility)
    private let handler: @Sendable (Update) -> Void
    private var reader: RolloutReader
    private var stream: FSEventStreamRef?
    private var appendTimer: DispatchSourceTimer?

    init(root: URL, handler: @escaping @Sendable (Update) -> Void) {
        reader = RolloutReader(root: root)
        self.handler = handler
    }

    func start() throws {
        try queue.sync {
            guard stream == nil else { return }
            let firstID = FSEventsGetCurrentEventId()
            reader = RolloutReader(root: reader.root)
            _ = try reader.scan(initial: true)
            var context = FSEventStreamContext(
                version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                retain: nil, release: nil, copyDescription: nil
            )
            let flags = kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes
                | kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagWatchRoot
            guard let newStream = FSEventStreamCreate(nil, { _, context, count, raw, flags, _ in
                guard let context else { return }
                let monitor = Unmanaged<CodexMonitor>.fromOpaque(context).takeUnretainedValue()
                let paths = Unmanaged<NSArray>.fromOpaque(raw).takeUnretainedValue() as! [String]
                let dropped = (0..<count).contains {
                    flags[$0] & UInt32(kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagRootChanged) != 0
                }
                monitor.changed(paths, rescan: dropped)
            }, &context, [reader.root.path] as CFArray, firstID, 0.15, UInt32(flags)) else {
                throw CocoaError(.fileReadUnknown)
            }
            FSEventStreamSetDispatchQueue(newStream, queue)
            guard FSEventStreamStart(newStream) else {
                FSEventStreamInvalidate(newStream)
                FSEventStreamRelease(newStream)
                throw CocoaError(.fileReadUnknown)
            }
            stream = newStream
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + .milliseconds(500), repeating: .milliseconds(500),
                           leeway: .milliseconds(70))
            var tick = 0
            timer.setEventHandler { [weak self] in
                guard let self else { return }
                tick += 1
                do {
                    let events = try tick.isMultiple(of: 20) ? reader.scan(initial: false) : reader.checkAppends()
                    if !events.isEmpty { handler(.events(events)) }
                } catch {
                    handler(.failed)
                }
            }
            appendTimer = timer
            timer.resume()
        }
    }

    func stop() {
        queue.sync {
            guard let stream else { return }
            appendTimer?.cancel()
            appendTimer = nil
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            self.stream = nil
        }
    }

    private func changed(_ paths: [String], rescan: Bool) {
        do {
            let events = try rescan ? reader.scan(initial: false) : paths.flatMap { try reader.update($0) }
            if !events.isEmpty { handler(.events(events)) }
        } catch {
            handler(.failed)
        }
    }
}
