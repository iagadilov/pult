import Foundation

/// Как попасть в сессию, которая живёт не во вкладке приложения Claude. Чистая логика, без запуска.
public enum TerminalJump {
    /// Warp кладёт в каждую вкладку переменную `WARP_FOCUS_URL` со ссылкой на саму эту вкладку.
    /// Берём только ссылку ожидаемого вида: из чужого окружения нельзя открывать что попало.
    public static func warpURL(environment: [String: String]) -> URL? {
        guard let raw = environment["WARP_FOCUS_URL"],
              raw.range(of: #"^warp[a-z]*://session/[0-9a-fA-F]{32}$"#, options: .regularExpression) != nil
        else { return nil }
        return URL(string: raw)
    }

    /// Скрипт для Terminal и iTerm2: выбирает вкладку, в которой запущен процесс, по её терминалу.
    public static func tabScript(bundleId: String, tty: String) -> String? {
        guard tty.range(of: #"^/dev/ttys[0-9]{3,4}$"#, options: .regularExpression) != nil else { return nil }
        switch bundleId {
        case "com.apple.Terminal":
            return """
            tell application id "com.apple.Terminal"
              repeat with w in windows
                repeat with t in tabs of w
                  if tty of t is "\(tty)" then
                    set selected of t to true
                    set index of w to 1
                    activate
                    return "ok"
                  end if
                end repeat
              end repeat
            end tell
            return "none"
            """
        case "com.googlecode.iterm2":
            return """
            tell application id "com.googlecode.iterm2"
              repeat with w in windows
                repeat with t in tabs of w
                  repeat with s in sessions of t
                    if tty of s is "\(tty)" then
                      select w
                      select t
                      select s
                      activate
                      return "ok"
                    end if
                  end repeat
                end repeat
              end repeat
            end tell
            return "none"
            """
        default:
            return nil
        }
    }

    /// Файл, который терминал выполняет при открытии: подключается к фоновой сессии.
    /// Первым делом удаляет сам себя, чтобы такие файлы не копились.
    public static func attachScript(bgId: String, cwd: String, claudePath: String) -> String? {
        guard bgId.range(of: #"^[0-9A-Za-z-]{4,64}$"#, options: .regularExpression) != nil else { return nil }
        let cd = cwd.isEmpty ? "" : "cd \(quote(cwd)) 2>/dev/null\n"
        return "#!/bin/zsh\nrm -f -- \"$0\"\n\(cd)exec \(quote(claudePath)) attach \(bgId)\n"
    }

    /// Строка в одинарных кавычках для оболочки.
    public static func quote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Разбирает блок `KERN_PROCARGS2`: число аргументов, путь, аргументы, затем переменные окружения.
    /// Отдаёт только запрошенные имена: в окружении бывают ключи, остальное не читаем и не храним.
    public static func environment(fromProcArgs data: [UInt8], names: Set<String>) -> [String: String] {
        guard data.count > 4 else { return [:] }
        let argc = Int(data[0]) | Int(data[1]) << 8 | Int(data[2]) << 16 | Int(data[3]) << 24
        var i = 4
        while i < data.count, data[i] != 0 { i += 1 }          // путь к программе
        while i < data.count, data[i] == 0 { i += 1 }          // выравнивание нулями
        var left = argc
        while left > 0, i < data.count {
            while i < data.count, data[i] != 0 { i += 1 }
            i += 1
            left -= 1
        }
        var out: [String: String] = [:]
        while i < data.count, out.count < names.count {
            let start = i
            while i < data.count, data[i] != 0 { i += 1 }
            if i == start { break }                            // пустая строка: окружение кончилось
            if let eq = data[start..<i].firstIndex(of: 0x3D),
               let name = String(bytes: data[start..<eq], encoding: .utf8), names.contains(name),
               let value = String(bytes: data[(eq + 1)..<i], encoding: .utf8) {
                out[name] = value
            }
            i += 1
        }
        return out
    }
}
