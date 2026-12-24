import Foundation

/// How to get to a session that does not live in a Claude app tab. Pure logic, launches nothing.
public enum TerminalJump {
    /// Warp gives every tab a `WARP_FOCUS_URL` variable with a link to that very tab.
    /// Only a link of the expected shape is accepted: never open arbitrary values from another environment.
    public static func warpURL(environment: [String: String]) -> URL? {
        guard let raw = environment["WARP_FOCUS_URL"],
              raw.range(of: #"^warp[a-z]*://session/[0-9a-fA-F]{32}$"#, options: .regularExpression) != nil
        else { return nil }
        return URL(string: raw)
    }

    /// A script for Terminal and iTerm2: selects the tab that runs the process, by its tty.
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

    /// The file a terminal runs when it opens: attaches to a background session.
    /// It deletes itself first, so such files do not pile up.
    public static func attachScript(bgId: String, cwd: String, claudePath: String) -> String? {
        guard bgId.range(of: #"^[0-9A-Za-z-]{4,64}$"#, options: .regularExpression) != nil else { return nil }
        let cd = cwd.isEmpty ? "" : "cd \(quote(cwd)) 2>/dev/null\n"
        return "#!/bin/zsh\nrm -f -- \"$0\"\n\(cd)exec \(quote(claudePath)) attach \(bgId)\n"
    }

    /// A single-quoted string for the shell.
    public static func quote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Parses a `KERN_PROCARGS2` block: argument count, path, arguments, then environment variables.
    /// Returns only the requested names: environments hold secrets, the rest is neither read out nor stored.
    public static func environment(fromProcArgs data: [UInt8], names: Set<String>) -> [String: String] {
        guard data.count > 4 else { return [:] }
        let argc = Int(data[0]) | Int(data[1]) << 8 | Int(data[2]) << 16 | Int(data[3]) << 24
        var i = 4
        while i < data.count, data[i] != 0 { i += 1 }          // path to the program
        while i < data.count, data[i] == 0 { i += 1 }          // zero padding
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
            if i == start { break }                            // an empty string: the environment is over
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
