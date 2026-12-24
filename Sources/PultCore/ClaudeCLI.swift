import Foundation

/// One row of `claude agents --json`: a live session (app, terminal or background).
public struct AgentRow: Equatable {
    public var pid: Int?
    public var bgId: String?        // short id of a background session, for `claude attach`
    public var sessionId: String?   // Claude Code session id (also the transcript file name)
    public var cwd: String
    public var kind: String         // interactive / background
    public var name: String
    public var status: String?      // idle / busy / waiting / shell
    public var waitingFor: String?  // «permission prompt», «input needed»
    public var state: String?       // background sessions only: blocked and so on
    public var startedAt: Date?

    public init(
        pid: Int? = nil, bgId: String? = nil, sessionId: String? = nil, cwd: String = "",
        kind: String = "interactive", name: String = "", status: String? = nil,
        waitingFor: String? = nil, state: String? = nil, startedAt: Date? = nil
    ) {
        self.pid = pid; self.bgId = bgId; self.sessionId = sessionId; self.cwd = cwd
        self.kind = kind; self.name = name; self.status = status
        self.waitingFor = waitingFor; self.state = state; self.startedAt = startedAt
    }

    /// Waits for a person: an open request (permission, input) or a background session in the blocked state.
    public var isWaiting: Bool { status == "waiting" || (status == nil && state == "blocked") }
    public var isBusy: Bool { status == "busy" }

    /// Parses the command output. Broken rows are skipped, never fatal.
    /// nil: this is not the list we know, so the format has probably changed. An empty list is a valid answer.
    public static func parse(_ data: Data) -> [AgentRow]? {
        guard let list = try? JSONSerialization.jsonObject(with: data) as? [Any] else { return nil }
        let raw = list.compactMap { $0 as? [String: Any] }
        if raw.isEmpty, !list.isEmpty { return nil }
        return raw.map { d in
            AgentRow(
                pid: JSONValue.int(d["pid"]),
                bgId: d["id"] as? String,
                sessionId: d["sessionId"] as? String,
                cwd: d["cwd"] as? String ?? "",
                kind: d["kind"] as? String ?? "interactive",
                name: d["name"] as? String ?? "",
                status: d["status"] as? String,
                waitingFor: d["waitingFor"] as? String,
                state: d["state"] as? String,
                startedAt: JSONValue.dateMs(d["startedAt"])
            )
        }
    }
}

/// Small helpers for reading someone else's JSON, where types may drift.
public enum JSONValue {
    public static func int(_ v: Any?) -> Int? {
        if let n = v as? NSNumber { return n.intValue }
        if let s = v as? String { return Int(s) }
        return nil
    }

    public static func double(_ v: Any?) -> Double? {
        if let n = v as? NSNumber { return n.doubleValue }
        if let s = v as? String { return Double(s) }
        return nil
    }

    /// Time in milliseconds since 1970.
    public static func dateMs(_ v: Any?) -> Date? {
        guard let ms = double(v), ms > 0 else { return nil }
        return Date(timeIntervalSince1970: ms / 1000)
    }

    public static func string(_ v: Any?) -> String? {
        guard let s = v as? String else { return nil }
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    public static func dict(_ v: Any?) -> [String: Any]? { v as? [String: Any] }
}

public struct CommandResult {
    public var status: Int32
    public var stdout: Data
    public var timedOut: Bool
}

public enum ClaudeCLI {
    /// Looks for `claude` by full path. An app started from Finder or at login
    /// has a different PATH from the terminal, so PATH cannot be trusted here.
    public static func locate(home: String = NSHomeDirectory()) -> String? {
        let candidates = [
            home + "/.local/bin/claude",
            "/opt/homebrew/bin/claude",
            "/usr/local/bin/claude",
            home + "/.claude/local/claude",
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Runs a program with plain arguments (no shell) and waits no longer than `timeout` seconds.
    public static func run(
        _ path: String, _ args: [String], cwd: String? = nil, timeout: TimeInterval = 5
    ) -> CommandResult {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        if let cwd, FileManager.default.fileExists(atPath: cwd) {
            p.currentDirectoryURL = URL(fileURLWithPath: cwd)
        }
        var env = ProcessInfo.processInfo.environment
        let home = NSHomeDirectory()
        env["HOME"] = home
        env["PATH"] = "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        p.environment = env

        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice

        var collected = Data()
        let readDone = DispatchSemaphore(value: 0)
        do {
            try p.run()
        } catch {
            return CommandResult(status: -1, stdout: Data(), timedOut: false)
        }
        DispatchQueue.global(qos: .utility).async {
            collected = out.fileHandleForReading.readDataToEndOfFile()
            readDone.signal()
        }
        var timedOut = false
        if readDone.wait(timeout: .now() + timeout) == .timedOut {
            timedOut = true
            p.terminate()
            _ = readDone.wait(timeout: .now() + 1)
        }
        p.waitUntilExit()
        return CommandResult(status: p.terminationStatus, stdout: collected, timedOut: timedOut)
    }

    public static func agents(claudePath: String) -> [AgentRow]? {
        let r = run(claudePath, ["agents", "--json"], timeout: 5)
        guard r.status == 0, !r.timedOut else { return nil }
        return AgentRow.parse(r.stdout)
    }
}
