import Foundation

/// Чтение текстов реплик из транскриптов Claude Code (`~/.claude/projects/*/<id>.jsonl`).
/// Файлы бывают по 50 МБ, поэтому отображаем их в память и ищем нужную строку, а не разбираем целиком.
public final class FileTranscripts: TranscriptReading {
    private let projectsDir: String
    private let lock = NSLock()
    private var pathCache: [String: (path: String?, checkedAt: Date)] = [:]
    private var messageCache: [String: String] = [:]
    private var missedAt: [String: Date] = [:]   // реплику не нашли: не перечитываем большие файлы каждый опрос
    private var lastCache: [String: (stamp: String, text: String?)] = [:]
    private var dirs: (list: [String], at: Date) = ([], .distantPast)

    public init(home: String = NSHomeDirectory()) {
        projectsDir = home + "/.claude/projects"
    }

    private func projectDirs() -> [String] {
        if Date().timeIntervalSince(dirs.at) < 60 { return dirs.list }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: projectsDir)) ?? []
        dirs = (names.map { projectsDir + "/" + $0 }, Date())
        return dirs.list
    }

    private func path(for cliSessionId: String) -> String? {
        // Номер сессии приходит из чужих файлов: не даём ему стать частью пути.
        guard cliSessionId.range(of: #"^[A-Za-z0-9-]{8,64}$"#, options: .regularExpression) != nil else { return nil }
        if let hit = pathCache[cliSessionId] {
            if hit.path != nil || Date().timeIntervalSince(hit.checkedAt) < 60 { return hit.path }
        }
        let found = projectDirs()
            .map { $0 + "/" + cliSessionId + ".jsonl" }
            .first { FileManager.default.fileExists(atPath: $0) }
        pathCache[cliSessionId] = (found, Date())
        return found
    }

    public func messageText(cliSessionIds: [String], uuid: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        if let cached = messageCache[uuid] { return cached }
        if let missed = missedAt[uuid], Date().timeIntervalSince(missed) < 300 { return nil }
        guard uuid.range(of: #"^[A-Za-z0-9-]{8,64}$"#, options: .regularExpression) != nil else { return nil }
        let needle = Data("\"uuid\":\"\(uuid)\"".utf8)
        for id in cliSessionIds {
            guard let p = path(for: id),
                  let data = try? Data(contentsOf: URL(fileURLWithPath: p), options: .alwaysMapped),
                  let hit = data.range(of: needle) else { continue }
            let start = data[..<hit.lowerBound].lastIndex(of: 0x0A).map { $0 + 1 } ?? data.startIndex
            let end = data[hit.upperBound...].firstIndex(of: 0x0A) ?? data.endIndex
            if let text = Self.text(fromLine: data.subdata(in: start..<end)) {
                messageCache[uuid] = text
                return text
            }
        }
        missedAt[uuid] = Date()
        return nil
    }

    public func lastAssistantText(cliSessionId: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        guard let p = path(for: cliSessionId),
              let attrs = try? FileManager.default.attributesOfItem(atPath: p) else { return nil }
        let size = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
        let mtime = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let stamp = "\(size)-\(mtime)"
        if let cached = lastCache[cliSessionId], cached.stamp == stamp { return cached.text }

        var text: String?
        if let fh = FileHandle(forReadingAtPath: p) {
            defer { try? fh.close() }
            let tail: UInt64 = 512 * 1024
            let offset = size > tail ? size - tail : 0
            try? fh.seek(toOffset: offset)
            let data = (try? fh.readToEnd()) ?? Data()
            var lines = data.split(separator: 0x0A, omittingEmptySubsequences: true)
            if offset > 0, !lines.isEmpty { lines.removeFirst() }   // первая строка могла обрезаться
            let marker = Data("\"type\":\"assistant\"".utf8)
            for line in lines.reversed() where line.range(of: marker) != nil {
                if let t = Self.text(fromLine: Data(line)) { text = t; break }
            }
        }
        lastCache[cliSessionId] = (stamp, text)
        return text
    }

    /// Текст из одной строки транскрипта: текстовые блоки реплики Claude,
    /// а если их нет, вопрос из вызова инструмента (вопрос пользователю, утверждение плана).
    static func text(fromLine line: Data) -> String? {
        guard let d = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              (d["type"] as? String) == "assistant",
              (d["isSidechain"] as? Bool) != true,
              let message = d["message"] as? [String: Any] else { return nil }
        if let s = message["content"] as? String { return TextTools.nonEmpty(s) }
        guard let blocks = message["content"] as? [[String: Any]] else { return nil }
        let texts = blocks.compactMap { b -> String? in
            (b["type"] as? String) == "text" ? TextTools.nonEmpty(b["text"] as? String) : nil
        }
        if !texts.isEmpty { return texts.joined(separator: "\n") }
        for b in blocks where (b["type"] as? String) == "tool_use" {
            let name = b["name"] as? String ?? ""
            let input = b["input"] as? [String: Any] ?? [:]
            if name == "AskUserQuestion",
               let qs = input["questions"] as? [[String: Any]],
               let q = TextTools.nonEmpty(qs.first?["question"] as? String) {
                return q
            }
            if name == "ExitPlanMode" { return L("Ждёт утверждения плана?", "Waiting for plan approval?") }
        }
        return nil
    }
}

/// Читает всё с диска и из `claude agents --json`. Ничего не меняет.
public final class LiveSources {
    public let home: String
    public let claudePath: String?
    public let transcripts: FileTranscripts
    private var appCache: [String: (stamp: Double, record: AppRecord?)] = [:]

    public init(home: String = NSHomeDirectory()) {
        self.home = home
        claudePath = ClaudeCLI.locate(home: home)
        transcripts = FileTranscripts(home: home)
    }

    public func load(now: Date = Date()) -> RawInputs {
        var warnings: [String] = []

        var agents: [AgentRow]?
        if let claudePath {
            agents = ClaudeCLI.agents(claudePath: claudePath)
            if agents == nil { warnings.append(L("claude agents --json не ответил", "claude agents --json did not respond")) }
        } else {
            warnings.append(L("программа claude не найдена", "claude was not found"))
        }

        let registry = loadRegistry()
        let (records, appWarning) = loadAppRecords(now: now)
        if let appWarning { warnings.append(appWarning) }

        return RawInputs(
            agents: agents, registry: registry, appRecords: records,
            transcripts: transcripts, now: now, warnings: warnings
        )
    }

    private func loadRegistry() -> [RegistryRecord] {
        let dir = home + "/.claude/sessions"
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []
        return names.filter { $0.hasSuffix(".json") }.compactMap { name in
            guard let data = FileManager.default.contents(atPath: dir + "/" + name),
                  let d = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
            return RegistryRecord.parse(d)
        }
    }

    /// Записи приложения. Файл разбираем заново, только если он изменился с прошлого опроса.
    private func loadAppRecords(now: Date) -> ([AppRecord], String?) {
        let fm = FileManager.default
        let base = home + "/Library/Application Support/Claude/claude-code-sessions"
        guard fm.fileExists(atPath: base) else {
            return ([], L("папка сессий приложения Claude не найдена", "Claude app session folder was not found"))
        }
        // Совсем старые файлы не трогаем. Запас большой: ждущую сессию показываем и через месяц.
        let oldest = now.addingTimeInterval(-90 * 86400).timeIntervalSince1970
        var records: [AppRecord] = []
        var seen = Set<String>()
        var files = 0
        var unreadable = 0

        for a in (try? fm.contentsOfDirectory(atPath: base)) ?? [] {
            let level1 = base + "/" + a
            for b in (try? fm.contentsOfDirectory(atPath: level1)) ?? [] {
                let level2 = level1 + "/" + b
                for name in (try? fm.contentsOfDirectory(atPath: level2)) ?? []
                where name.hasPrefix("local_") && name.hasSuffix(".json") {
                    let path = level2 + "/" + name
                    guard let attrs = try? fm.attributesOfItem(atPath: path),
                          let mtime = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970 else { continue }
                    if mtime < oldest { continue }
                    files += 1
                    seen.insert(path)
                    if let cached = appCache[path], cached.stamp == mtime {
                        if let r = cached.record { records.append(r) }
                        continue
                    }
                    var record: AppRecord?
                    if let data = fm.contents(atPath: path),
                       let d = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                        record = AppRecord.parse(d)
                    }
                    if record == nil { unreadable += 1 }
                    appCache[path] = (mtime, record)
                    if let record { records.append(record) }
                }
            }
        }
        appCache = appCache.filter { seen.contains($0.key) }

        // Одна сессия может лежать в двух папках (разные окружения): оставляем более свежую запись.
        var newest: [String: AppRecord] = [:]
        for r in records {
            if let old = newest[r.sessionId],
               (old.lastActivityAt ?? .distantPast) >= (r.lastActivityAt ?? .distantPast) { continue }
            newest[r.sessionId] = r
        }

        var warning: String?
        if files > 0, unreadable * 2 > files {
            warning = L("не удалось разобрать \(unreadable) из \(files) файлов приложения: возможно, поменялся формат", "could not read \(unreadable) of \(files) app files: the format may have changed")
        }
        return (Array(newest.values), warning)
    }
}

/// Хранилище своих пометок пульта.
public final class OverlayStore {
    public let url: URL

    public init(url: URL) { self.url = url }

    public func load() -> Overlay {
        guard let data = try? Data(contentsOf: url) else { return Overlay() }
        if let o = Overlay.decode(data) { return o }
        // Файл есть, но не читается (правка руками, сбой записи). Начинаем с чистого листа,
        // а нечитаемый файл откладываем рядом: следующая запись иначе стёрла бы цели и привязки.
        if !data.isEmpty {
            let aside = url.deletingPathExtension().appendingPathExtension("broken.json")
            try? data.write(to: aside, options: .atomic)
        }
        return Overlay()
    }

    public func save(_ overlay: Overlay) {
        AtomicFile.write(overlay.encoded(), to: url)
    }
}

public enum AtomicFile {
    /// Запись через временный файл и переименование: читатель не увидит половину файла.
    public static func write(_ data: Data, to url: URL) {
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}
