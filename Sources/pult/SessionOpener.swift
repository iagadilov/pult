import AppKit
import PultCore

/// Finds the app with the window that runs the process, and the tag of its tab.
enum ProcessTree {
    static func info(of pid: pid_t) -> proc_bsdinfo? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
        return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size ? info : nil
    }

    static func owningApp(of pid: pid_t) -> NSRunningApplication? {
        var current = pid
        for _ in 0..<12 {
            if let app = NSRunningApplication(processIdentifier: current), app.activationPolicy == .regular {
                return app
            }
            guard let p = info(of: current)?.pbi_ppid, p > 1 else { return nil }
            current = pid_t(p)
        }
        return nil
    }

    /// Terminal of the process: `/dev/ttys003`.
    static func tty(of pid: pid_t) -> String? {
        guard let dev = info(of: pid)?.e_tdev, dev != 0, dev != UInt32.max,
              let name = devname(dev_t(bitPattern: dev), S_IFCHR) else { return nil }
        return "/dev/" + String(cString: name)
    }

    /// Named environment variables of a process. The system reveals them only for your own processes.
    static func environment(of pid: pid_t, names: Set<String>) -> [String: String] {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 0 else { return [:] }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else { return [:] }
        return TerminalJump.environment(fromProcArgs: Array(buffer.prefix(size)), names: names)
    }
}

/// Opens a session where it lives: a Claude app tab, a terminal tab, a background session.
@MainActor
final class SessionOpener {
    /// How the last opening ended: visible in health.json.
    private(set) var last: [String: Any] = [:]
    var claudePath: String?

    enum Outcome: Equatable {
        case opened                 // the person is already there, the panel can close
        case message(String)        // could not open it, say what to do
    }

    func open(_ s: SessionInfo, all: [SessionInfo]) -> Outcome {
        if let appId = s.appId, let url = URL(string: "claude://claude.ai/epitaxy/" + appId) {
            return finish("app-link", NSWorkspace.shared.open(url), expect: "com.anthropic.claudefordesktop")
        }
        if let pid = s.pid, s.bgId == nil, let outcome = openTab(pid: pid_t(pid)) { return outcome }
        if let bg = s.bgId { return attach(bg, cwd: s.cwd, all: all) }
        if let cli = s.cliSessionId {
            copy("cd \(TerminalJump.quote(s.cwd)) && claude --resume \(cli)")
            return .message(L("Окно этой сессии не нашёл. Команду скопировал: вставь её в терминал", "Could not find this session’s window. The command is copied: paste it into a terminal"))
        }
        return .message(L("Не знаю, как открыть эту сессию", "No way to open this session"))
    }

    /// How the session would be opened. Opens nothing: for health.json and tooltips.
    func plannedMethod(_ s: SessionInfo) -> String {
        if s.appId != nil { return "app-link" }
        if let pid = s.pid, s.bgId == nil {
            let env = ProcessTree.environment(of: pid_t(pid), names: ["WARP_FOCUS_URL"])
            if TerminalJump.warpURL(environment: env) != nil { return "warp-link" }
            if let app = ProcessTree.owningApp(of: pid_t(pid)) {
                if let tty = ProcessTree.tty(of: pid_t(pid)), let id = app.bundleIdentifier,
                   TerminalJump.tabScript(bundleId: id, tty: tty) != nil { return "tab-script" }
                return "app-only"
            }
        }
        if s.bgId != nil { return claudePath == nil ? "copy" : "attach" }
        return "copy"
    }

    /// A terminal tab with a live session.
    private func openTab(pid: pid_t) -> Outcome? {
        let app = ProcessTree.owningApp(of: pid)
        let env = ProcessTree.environment(of: pid, names: ["WARP_FOCUS_URL"])
        if let url = TerminalJump.warpURL(environment: env), NSWorkspace.shared.open(url) {
            return finish("warp-link", true, expect: app?.bundleIdentifier)
        }
        guard let app, let bundleId = app.bundleIdentifier else { return nil }
        if let tty = ProcessTree.tty(of: pid), let source = TerminalJump.tabScript(bundleId: bundleId, tty: tty) {
            // The first time macOS asks whether Pult may control the terminal. Wait for the answer off the main thread,
            // or Pult would freeze together with the question. A refusal is fine: just bring the terminal forward.
            runScript(source) { [weak self] found in
                guard let self else { return }
                self.last["tab"] = found
                if !found { self.bringForward(app) }
            }
            return finish("tab-script", true, expect: bundleId)
        }
        bringForward(app)
        return finish("app-only", true, expect: bundleId)
    }

    private func runScript(_ source: String, done: @escaping @MainActor (Bool) -> Void) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", source]
        let out = Pipe()
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { p in
            let text = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            let found = p.terminationStatus == 0 && text.trimmingCharacters(in: .whitespacesAndNewlines) == "ok"
            Task { @MainActor in done(found) }
        }
        do { try process.run() } catch { Task { @MainActor in done(false) } }
    }

    /// A background session: open a terminal tab and attach to it.
    private func attach(_ bg: String, cwd: String, all: [SessionInfo]) -> Outcome {
        guard let claudePath, let script = TerminalJump.attachScript(bgId: bg, cwd: cwd, claudePath: claudePath) else {
            copy("claude attach \(bg)")
            return .message(L("Фоновая сессия. Команду скопировал: вставь её в терминал", "Background session. The command is copied: paste it into a terminal"))
        }
        let dir = PultPaths.state.deletingLastPathComponent().appendingPathComponent("open", isDirectory: true)
        let file = dir.appendingPathComponent("attach-\(bg).command")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data(script.utf8).write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
        } catch {
            copy("claude attach \(bg)")
            return .message(L("Фоновая сессия. Команду скопировал: вставь её в терминал", "Background session. The command is copied: paste it into a terminal"))
        }
        // The terminal with most of the person's sessions or, if there are none, the system one.
        var votes: [URL: Int] = [:]
        for s in all where s.place == .terminal {
            if let pid = s.pid, let url = ProcessTree.owningApp(of: pid_t(pid))?.bundleURL { votes[url, default: 0] += 1 }
        }
        let app = votes.max { $0.value < $1.value }?.key
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal")
        guard let app else { return .message(L("Не нашёл терминал", "No terminal found")) }
        NSWorkspace.shared.open([file], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
        return finish("attach", true, expect: Bundle(url: app)?.bundleIdentifier)
    }

    /// A panel opened by hover is not active, and its request to bring an app forward may be ignored.
    /// Opening by the app's address has no such limit.
    private func bringForward(_ app: NSRunningApplication) {
        if let url = app.bundleURL {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        } else {
            app.activate()
        }
    }

    private func copy(_ command: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command, forType: .string)
        last = ["method": "copy", "ok": false]
    }

    private func finish(_ method: String, _ ok: Bool, expect: String?) -> Outcome {
        last = ["method": method, "ok": ok, "expect": expect ?? ""]
        guard ok else { return .message(L("Не получилось открыть сессию", "Could not open the session")) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.last["front"] = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        }
        return .opened
    }
}
