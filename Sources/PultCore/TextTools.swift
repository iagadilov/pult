import Foundation

public enum TextTools {
    /// Убирает разметку и лишние пробелы, обрезает до `limit` знаков.
    public static func clean(_ s: String, limit: Int = 160) -> String {
        var t = s
        // [текст](ссылка) → текст
        t = t.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
        t = t.replacingOccurrences(of: "**", with: "")
        t = t.replacingOccurrences(of: "`", with: "")
        t = t.replacingOccurrences(of: "⏎", with: " ")
        // маркеры списков, заголовков и цитат в начале строки
        t = t.replacingOccurrences(of: #"^\s*(#{1,6}\s+|[-*•>]\s+|\d+[.)]\s+)"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.count > limit {
            let cut = t.prefix(limit - 1).trimmingCharacters(in: .whitespaces)
            return cut + "…"
        }
        return t
    }

    /// Содержательные строки реплики: без кода, таблиц и разделителей.
    static func contentLines(_ text: String) -> [String] {
        var inFence = false
        var lines: [String] = []
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") { inFence.toggle(); continue }
            if inFence || line.isEmpty { continue }
            if line.hasPrefix("|") { continue }                       // строки таблиц
            if line.allSatisfy({ "-=_*─ ".contains($0) }) { continue } // разделители
            lines.append(line)
        }
        return lines
    }

    /// Достаёт из реплики сам вопрос: последнюю строку с вопросительным знаком,
    /// а если вопроса нет, последнюю содержательную строку.
    public static func extractAsk(_ text: String, limit: Int = 160) -> String? {
        let lines = contentLines(text)
        guard !lines.isEmpty else { return nil }
        let picked = lines.last { $0.contains("?") } ?? lines[lines.count - 1]
        var result = clean(picked, limit: 10_000)
        if result.count > limit, let q = result.lastIndex(of: "?") {
            // В длинной строке берём последнее предложение с вопросом.
            let head = result[..<q]
            let enders: [Character] = [".", "!", "?", "…"]
            if let prevEnd = head.lastIndex(where: { enders.contains($0) }) {
                result = String(result[result.index(after: prevEnd)...q])
                    .trimmingCharacters(in: .whitespaces)
            }
        }
        let final = clean(result, limit: limit)
        return final.isEmpty ? nil : final
    }

    /// Реплика заканчивается вопросом к человеку: он стоит в одной из двух последних содержательных строк.
    /// Вопрос из середины длинного ответа не считаем: на него обычно отвечают ниже сами.
    public static func endsWithQuestion(_ text: String) -> Bool {
        contentLines(text).suffix(2).contains { line in
            clean(line, limit: 10_000).range(of: #"\?["»)*_\s]*$"#, options: .regularExpression) != nil
        }
    }

    /// Короткое имя проекта по рабочей папке. У рабочих копий (worktree) берём имя репозитория.
    public static func folderName(_ cwd: String) -> String {
        guard !cwd.isEmpty else { return "" }
        let parts = cwd.split(separator: "/").map(String.init)
        if let i = parts.firstIndex(of: ".claude"), i > 0, parts.count > i + 1, parts[i + 1] == "worktrees" {
            return parts[i - 1]
        }
        return parts.last ?? ""
    }

    /// «5 мин», «3 ч», «2 дн».
    public static func age(since: Date?, now: Date) -> String {
        guard let since else { return "" }
        let sec = max(0, now.timeIntervalSince(since))
        if sec < 60 { return L("сейчас", "now") }
        if sec < 3600 { return L("\(Int(sec / 60)) мин", "\(Int(sec / 60)) min") }
        if sec < 86400 { return L("\(Int(sec / 3600)) ч", "\(Int(sec / 3600)) h") }
        return L("\(Int(sec / 86400)) дн", "\(Int(sec / 86400)) d")
    }

    /// Сколько прошло или осталось: «14 мин», «1 ч 20 мин».
    public static func duration(_ seconds: Double) -> String {
        let m = Int((seconds / 60).rounded(.down))
        if m < 1 { return L("меньше минуты", "under a minute") }
        if m < 60 { return L("\(m) мин", "\(m) min") }
        let h = m / 60, rest = m % 60
        return rest == 0 ? L("\(h) ч", "\(h) h") : L("\(h) ч \(rest) мин", "\(h) h \(rest) min")
    }

    public static func waitingLabel(_ waitingFor: String?) -> String {
        switch waitingFor {
        case "permission prompt": return L("ждёт разрешения на действие", "waiting for permission")
        case "input needed": return L("ждёт твоего ответа", "waiting for your answer")
        case .some(let other) where !other.isEmpty: return L("ждёт: \(other)", "waiting: \(other)")
        default: return L("остановилась и ждёт тебя", "stopped and waiting for you")
        }
    }

    /// Русское склонение после числа: 1 хвост, 2 хвоста, 5 хвостов.
    public static func plural(_ n: Int, _ one: String, _ few: String, _ many: String) -> String {
        if !Lang.isRussian { return n == 1 ? one : many }
        let n10 = abs(n) % 10, n100 = abs(n) % 100
        if n10 == 1, n100 != 11 { return one }
        if (2...4).contains(n10), !(12...14).contains(n100) { return few }
        return many
    }

    public static func nonEmpty(_ s: String?) -> String? {
        guard let s else { return nil }
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
}
