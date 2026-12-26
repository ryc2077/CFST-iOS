import Foundation

/// 内置 sing-box 子进程（`CFNew.app/Contents/Resources/bin/sing-box`，官方 1.14.11 darwin-arm64）。
/// 主代理进程（flavor: main）与 Stage-2 探测进程（flavor: probe）都走这里：
/// 写配置 → `sing-box run -c <config>` → 等 127.0.0.1 端口就绪；停止时 `SIGTERM` → 2 秒后 `SIGKILL` 兜底。
final class SingBoxProcess {

    static let binaryRelativePath = "bin/sing-box"

    /// 定位 App 包内置的 sing-box 可执行文件
    static func bundledBinaryURL() -> URL? {
        if let res = Bundle.main.resourceURL {
            let url = res.appendingPathComponent(binaryRelativePath)
            if FileManager.default.isExecutableFile(atPath: url.path) { return url }
        }
        if let url = Bundle.main.url(forResource: "sing-box", withExtension: nil, subdirectory: "bin"),
           FileManager.default.isExecutableFile(atPath: url.path) {
            return url
        }
        return nil
    }

    private let flavor: String
    private let lock = NSLock()
    private var process: Process?
    private var outputHandle: FileHandle?
    private var expectedStop = false
    private(set) var isRunning = false
    private(set) var lastError = ""
    private(set) var pid: Int32 = 0

    /// 非预期退出回调（崩溃 / 被外部杀掉）；主动 `stop()` 不会触发
    var onUnexpectedExit: ((String) -> Void)?

    init(flavor: String) {
        self.flavor = flavor
    }

    /// 启动 `sing-box run -c <config>`；`waitPorts` 非空时等待这些 127.0.0.1 端口就绪（最长 timeout 秒）
    @discardableResult
    func start(configJSON: String, waitPorts: [Int] = [], timeout: TimeInterval = 6.0) -> Bool {
        lastError = ""
        guard let binary = SingBoxProcess.bundledBinaryURL() else {
            lastError = "未找到内置 sing-box 内核（Contents/Resources/bin/sing-box）"
            return false
        }
        guard let configURL = SettingsStore.writeConfig(configJSON, flavor: flavor) else {
            lastError = "无法写入 sing-box 配置"
            return false
        }

        stop()

        let logURL = SettingsStore.logURL(flavor: flavor)
        let fm = FileManager.default
        if !fm.fileExists(atPath: logURL.path) {
            fm.createFile(atPath: logURL.path, contents: nil)
        }
        guard let handle = try? FileHandle(forWritingTo: logURL) else {
            lastError = "无法打开 sing-box 日志文件"
            return false
        }
        handle.seekToEndOfFile()
        let stamp = "---- start \(ISO8601DateFormatter().string(from: Date())) ----\n"
        if let data = stamp.data(using: .utf8) { handle.write(data) }

        let proc = Process()
        proc.executableURL = binary
        proc.arguments = ["run", "-c", configURL.path]
        proc.currentDirectoryURL = SettingsStore.supportDir()
        proc.standardOutput = handle
        proc.standardError = handle

        lock.lock()
        expectedStop = false
        outputHandle = handle
        process = proc
        lock.unlock()

        proc.terminationHandler = { [weak self] p in
            guard let self = self else { return }
            self.lock.lock()
            let wasExpected = self.expectedStop
            let wasCurrent = self.process === p
            if wasCurrent { self.isRunning = false }
            self.lock.unlock()
            if wasCurrent && !wasExpected {
                let tail = SingBoxProcess.logTail(flavor: self.flavor)
                self.onUnexpectedExit?(tail)
            }
        }

        do {
            try proc.run()
        } catch {
            lastError = "sing-box 启动失败：\(error.localizedDescription)"
            lock.lock()
            process = nil
            outputHandle = nil
            lock.unlock()
            try? handle.close()
            return false
        }
        lock.lock()
        pid = proc.processIdentifier
        isRunning = true
        lock.unlock()

        if !waitPorts.isEmpty {
            let ok = SingBoxProcess.waitForPorts(waitPorts, timeout: timeout, isAlive: { [weak self] in self?.isRunning ?? false })
            if !ok {
                let tail = SingBoxProcess.logTail(flavor: flavor)
                lastError = "sing-box 端口未就绪（127.0.0.1:\(waitPorts.first ?? 0)）：\(tail)"
                stop()
                return false
            }
        }
        return true
    }

    /// 停止子进程：SIGTERM → 等待 2 秒 → SIGKILL 兜底
    func stop() {
        lock.lock()
        let proc = process
        let handle = outputHandle
        expectedStop = true
        process = nil
        outputHandle = nil
        isRunning = false
        pid = 0
        lock.unlock()

        if let p = proc {
            if p.isRunning {
                p.terminate()
                let deadline = Date().addingTimeInterval(2.0)
                while p.isRunning && Date() < deadline {
                    usleep(40_000)
                }
                if p.isRunning {
                    kill(p.processIdentifier, SIGKILL)
                }
            }
        }
        try? handle?.close()
    }

    // MARK: - 辅助

    /// 等待 127.0.0.1 上的端口开始监听（TCP connect 成功即视为就绪）
    static func waitForPorts(_ ports: [Int], timeout: TimeInterval, isAlive: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if !isAlive() { return false }
            if ports.allSatisfy({ isTCPListening(port: $0) }) { return true }
            usleep(120_000)
        }
        return false
    }

    static func isTCPListening(port: Int) -> Bool {
        #if canImport(Glibc)
        let fd = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
        #else
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        #endif
        if fd < 0 { return false }
        defer { close(fd) }
        var addr = sockaddr_in()
        #if canImport(Darwin)
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        #endif
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(UInt16(clamping: port)).bigEndian
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        let ok = withUnsafePointer(to: &addr) { ptr -> Bool in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                connect(fd, sa, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0
            }
        }
        return ok
    }

    /// 日志最后 N 行（用于错误提示）
    static func logTail(flavor: String, lines: Int = 4) -> String {
        guard let text = try? String(contentsOf: SettingsStore.logURL(flavor: flavor), encoding: .utf8) else { return "" }
        let arr = text.components(separatedBy: .newlines).filter { !$0.isEmpty && !$0.hasPrefix("---- start") }
        let tail = arr.suffix(lines).joined(separator: " / ")
        return String(tail.suffix(300))
    }
}
