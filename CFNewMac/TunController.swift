import Foundation

/// TUN 模式控制（`osascript ... with administrator privileges`）：
/// - 启动：`nohup <sing-box> run -c <tun config> >> <tun.log> 2>&1 & echo $!` → 返回 root 进程 pid
/// - 停止：`kill -TERM <pid>`（0.4 秒后 SIGKILL 兜底）
/// 启动 / 停止时 macOS 会弹一次 Touch ID / 管理员密码（系统授权缓存约 5 分钟）。
final class TunController {

    static let shared = TunController()

    /// osascript / 启动失败（带中文提示）
    struct Failure: Error {
        let message: String
    }

    private let lock = NSLock()
    private(set) var rootPID: Int32 = 0
    private(set) var isRunning = false

    private init() {}

    /// 启动 TUN（阻塞直到 osascript 返回；调用方应在后台线程执行）
    func start(configURL: URL) -> Result<Int32, Failure> {
        guard let binary = SingBoxProcess.bundledBinaryURL() else {
            return .failure(Failure(message: "未找到内置 sing-box 内核（Contents/Resources/bin/sing-box）"))
        }
        let binPath = binary.path
        let configPath = configURL.path
        let logPath = SettingsStore.logURL(flavor: "tun").path
        let shell = "pkill -TERM -f \(shellQuote(configPath)) 2>/dev/null; sleep 0.3; " +
            "nohup \(shellQuote(binPath)) run -c \(shellQuote(configPath)) >> \(shellQuote(logPath)) 2>&1 & echo $!"
        switch runOsascriptAdmin(shell: shell, prompt: "CFNew 优选需要管理员权限来启动 TUN 模式") {
        case .failure(let failure):
            return .failure(failure)
        case .success(let output):
            let lines = output.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: .newlines)
            let pidText = (lines.last ?? "").trimmingCharacters(in: .whitespaces)
            let pid = Int32(pidText) ?? 0
            guard pid > 0 else {
                return .failure(Failure(message: "TUN 进程未启动：\(SingBoxProcess.logTail(flavor: "tun"))"))
            }
            var alive = false
            let deadline = Date().addingTimeInterval(2.0)
            while Date() < deadline {
                if kill(pid, 0) == 0 || errno == EPERM {
                    alive = true
                    break
                }
                usleep(100_000)
            }
            guard alive else {
                return .failure(Failure(message: "TUN 进程已退出：\(SingBoxProcess.logTail(flavor: "tun"))"))
            }
            lock.lock()
            rootPID = pid
            isRunning = true
            lock.unlock()
            try? String(pid).write(to: SettingsStore.tunPIDURL(), atomically: true, encoding: .utf8)
            return .success(pid)
        }
    }

    /// 停止 TUN（阻塞直到 osascript 返回）
    func stop() {
        lock.lock()
        let pid: Int32 = rootPID > 0 ? rootPID : TunController.readSavedPID()
        rootPID = 0
        isRunning = false
        lock.unlock()
        defer { try? FileManager.default.removeItem(at: SettingsStore.tunPIDURL()) }
        guard pid > 0 else { return }
        let shell = "kill -TERM \(pid) 2>/dev/null; sleep 0.4; kill -KILL \(pid) 2>/dev/null; true"
        _ = runOsascriptAdmin(shell: shell, prompt: "CFNew 优选需要管理员权限来停止 TUN 模式")
    }

    /// 启动前清理：把上次遗留（同配置路径）的 root sing-box 进程尽量结束掉
    func cleanupLeftoverSync() {
        let saved = TunController.readSavedPID()
        guard saved > 0 else { return }
        let alive = kill(saved, 0) == 0 || errno == EPERM
        if !alive {
            try? FileManager.default.removeItem(at: SettingsStore.tunPIDURL())
        }
    }

    /// 当前记录的 TUN 进程是否仍在运行
    func isAlive() -> Bool {
        lock.lock()
        let pid = rootPID > 0 ? rootPID : TunController.readSavedPID()
        lock.unlock()
        guard pid > 0 else { return false }
        return kill(pid, 0) == 0 || errno == EPERM
    }

    static func readSavedPID() -> Int32 {
        guard let text = try? String(contentsOf: SettingsStore.tunPIDURL(), encoding: .utf8) else { return 0 }
        return Int32(text.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
    }

    // MARK: - osascript

    private func runOsascriptAdmin(shell: String, prompt: String) -> Result<String, Failure> {
        let script = "do shell script \"\(appleScriptStringLiteral(shell))\" with prompt \"\(appleScriptStringLiteral(prompt))\" with administrator privileges"
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", script]
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe
        do {
            try proc.run()
        } catch {
            return .failure(Failure(message: "无法调用 osascript：\(error.localizedDescription)"))
        }
        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        let stdout = String(data: outData, encoding: .utf8) ?? ""
        if proc.terminationStatus != 0 {
            let stderr = String(data: errData, encoding: .utf8) ?? ""
            if stderr.contains("-128") || stderr.localizedCaseInsensitiveContains("cancel") || stderr.contains("User canceled") {
                return .failure(Failure(message: "已取消管理员授权"))
            }
            let brief = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return .failure(Failure(message: "管理员授权失败：\(brief.isEmpty ? "退出码 \(proc.terminationStatus)" : brief)"))
        }
        return .success(stdout)
    }

    private func appleScriptStringLiteral(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }

    private func shellQuote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
