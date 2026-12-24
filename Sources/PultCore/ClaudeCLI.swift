import Foundation

/// Одна строка из `claude agents --json`: живая сессия (приложение, терминал или фон).
public struct AgentRow: Equatable {
    public var pid: Int?
    public var bgId: String?        // короткий номер фоновой сессии для `claude attach`
    public var sessionId: String?   // номер сессии Claude Code (он же имя файла транскрипта)
    public var cwd: String
    public var kind: String         // interactive / background
    public var name: String
    public var status: String?      // idle / busy / waiting / shell
    public var waitingFor: String?  // «permission prompt», «input needed»
    public var state: String?       // у фоновых: blocked и т.п.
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

    /// Ждёт человека: открытый запрос (разрешение, ввод) либо фоновая сессия в состоянии blocked.
    public var isWaiting: Bool { status == "waiting" || (status == nil && state == "blocked") }
    public var isBusy: Bool { status == "busy" }

    /// Разбирает вывод команды. Незнакомые и битые строки пропускает, а не падает.
    public static func parse(_ data: Data) -> [AgentRow] {
        guard let raw = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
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

/// Мелкие помощники для чтения чужого JSON, где типы могут плавать.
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

    /// Время в миллисекундах с 1970 года.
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
    /// Ищем `claude` по полным путям. У приложения, запущенного из Finder или при входе,
    /// PATH не тот, что в терминале, поэтому на поиск по PATH полагаться нельзя.
    public static func locate(home: String = NSHomeDirectory()) -> String? {
        let candidates = [
            home + "/.local/bin/claude",
            "/opt/homebrew/bin/claude",
            "/usr/local/bin/claude",
            home + "/.claude/local/claude",
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Запускает программу аргументами (без оболочки) и ждёт не дольше `timeout` секунд.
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
