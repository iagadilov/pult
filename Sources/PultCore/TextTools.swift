import Foundation

public enum TextTools {
    /// Strips markup and extra spaces, cuts to `limit` characters.
    public static func clean(_ s: String, limit: Int = 160) -> String {
        var t = s
        // [text](link) → text
        t = t.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
        t = t.replacingOccurrences(of: "**", with: "")
        t = t.replacingOccurrences(of: "`", with: "")
        t = t.replacingOccurrences(of: "⏎", with: " ")
        // list, heading and quote markers at the start of a line
        t = t.replacingOccurrences(of: #"^\s*(#{1,6}\s+|[-*•>]\s+|\d+[.)]\s+)"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.count > limit {
            let cut = t.prefix(limit - 1).trimmingCharacters(in: .whitespaces)
            return cut + "…"
        }
        return t
    }

    /// Meaningful lines of a message: no code, tables or dividers.
    static func contentLines(_ text: String) -> [String] {
        var inFence = false
        var lines: [String] = []
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") { inFence.toggle(); continue }
            if inFence || line.isEmpty { continue }
            if line.hasPrefix("|") { continue }                       // table rows
            if line.allSatisfy({ "-=_*─ ".contains($0) }) { continue } // dividers
            lines.append(line)
        }
        return lines
    }

    /// Extracts the question from a message: the last line with a question mark
    /// or, if there is no question, the last meaningful line.
    public static func extractAsk(_ text: String, limit: Int = 160) -> String? {
        let lines = contentLines(text)
        guard !lines.isEmpty else { return nil }
        let picked = lines.last { $0.contains("?") } ?? lines[lines.count - 1]
        var result = clean(picked, limit: 10_000)
        if result.count > limit, let q = result.lastIndex(of: "?") {
            // In a long line, take the last sentence with a question.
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

    /// The message ends with a question to the person: it is in one of the last two meaningful lines.
    /// A question in the middle of a long answer does not count: it is usually answered further down.
    public static func endsWithQuestion(_ text: String) -> Bool {
        contentLines(text).suffix(2).contains { line in
            clean(line, limit: 10_000).range(of: #"\?["»)*_\s]*$"#, options: .regularExpression) != nil
        }
    }

    /// Short project name from the working folder. For worktrees, use the repository name.
    public static func folderName(_ cwd: String) -> String {
        guard !cwd.isEmpty else { return "" }
        let parts = cwd.split(separator: "/").map(String.init)
        if let i = parts.firstIndex(of: ".claude"), i > 0, parts.count > i + 1, parts[i + 1] == "worktrees" {
            return parts[i - 1]
        }
        return parts.last ?? ""
    }

    /// "5 min", "3 h", "2 d".
    public static func age(since: Date?, now: Date) -> String {
        guard let since else { return "" }
        let sec = max(0, now.timeIntervalSince(since))
        if sec < 60 { return L("сейчас", "now") }
        if sec < 3600 { return L("\(Int(sec / 60)) мин", "\(Int(sec / 60)) min") }
        if sec < 86400 { return L("\(Int(sec / 3600)) ч", "\(Int(sec / 3600)) h") }
        return L("\(Int(sec / 86400)) дн", "\(Int(sec / 86400)) d")
    }

    /// How much has passed or is left: "14 min", "1 h 20 min".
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

    /// Plural forms after a number: Russian has three, English has two.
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
