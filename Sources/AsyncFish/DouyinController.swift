import AppKit

/// 只操作自己启动并仍持有 Process 句柄的 Chrome，绝不按应用名称关窗。
@MainActor
final class DouyinController {
    enum LaunchError: LocalizedError {
        case noChrome, profileBusy, unsafeProfile

        var errorDescription: String? {
            switch self {
            case .noChrome: "找不到 Google Chrome，请先安装"
            case .profileBusy: "专用浏览器仍在运行，请稍后再试"
            case .unsafeProfile: "无法使用独立的 Chrome 目录"
            }
        }
    }

    static let homePage = URL(string: "https://www.douyin.com/")!
    private let profile: URL
    private var process: Process?
    private var stopping = false

    init(profile: URL) {
        self.profile = profile
    }

    var runningPID: pid_t? {
        guard let process, process.isRunning else { return nil }
        return process.processIdentifier
    }

    func open() throws {
        guard runningPID == nil else { throw LaunchError.profileBusy }
        let chrome = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome")
            ?? URL(fileURLWithPath: "/Applications/Google Chrome.app")
        guard let executable = Bundle(url: chrome)?.executableURL else { throw LaunchError.noChrome }

        let files = FileManager.default
        try files.createDirectory(at: profile, withIntermediateDirectories: true)
        guard profile.physicalURL.path == profile.path
        else { throw LaunchError.unsafeProfile }
        // 避免 Chrome 将启动请求转交给崩溃后遗留的另一实例。
        let lock = profile.appendingPathComponent("SingletonLock")
        if let link = try? files.destinationOfSymbolicLink(atPath: lock.path),
           let pid = link.split(separator: "-").last.flatMap({ pid_t($0) }),
           pid > 0, kill(pid, 0) == 0 {
            throw LaunchError.profileBusy
        }

        let instance = Process()
        instance.executableURL = executable
        instance.arguments = [
            "--user-data-dir=\(profile.path)", "--app=\(Self.homePage.absoluteString)",
            "--window-size=450,800", "--no-first-run", "--no-default-browser-check",
            "--disable-background-mode", "--disable-sync"
        ]
        instance.standardInput = FileHandle.nullDevice
        instance.standardOutput = FileHandle.nullDevice
        instance.standardError = FileHandle.nullDevice
        try instance.run()
        process = instance
        stopping = false
    }

    var isFrontmost: Bool {
        guard let pid = runningPID else { return false }
        return NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
    }

    /// Chrome 最后一个窗口关闭后，macOS 上的进程可能仍然常驻。
    /// 仅查询窗口所属 PID、层级和尺寸，不读取画面或标题。最小化的窗口也算存在。
    func hasWindow() -> Bool? {
        guard let pid = runningPID, !stopping else { return false }
        guard let windows = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID)
                as? [[String: Any]] else { return nil }
        return windows.contains { window in
            guard window[kCGWindowOwnerPID as String] as? pid_t == pid,
                  window[kCGWindowLayer as String] as? Int == 0,
                  let bounds = window[kCGWindowBounds as String] as? [String: Double],
                  let width = bounds["Width"], let height = bounds["Height"]
            else { return false }
            return width >= 120 && height >= 120
        }
    }

    func activate() {
        guard let pid = runningPID, !stopping else { return }
        NSRunningApplication(processIdentifier: pid)?.activate(options: [])
    }

    func close() {
        guard let process, process.isRunning, !stopping else { return }
        stopping = true
        process.terminate()
    }
}
