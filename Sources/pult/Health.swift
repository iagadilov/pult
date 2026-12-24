import Foundation
import PultCore

/// Папка пульта в домашнем каталоге: пометки, журнал, файл здоровья.
enum PultPaths {
    static var dir: URL {
        let url = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".session-pult")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    static var health: URL { dir.appendingPathComponent("health.json") }
    static var state: URL { dir.appendingPathComponent("state.json") }
    static var time: URL { dir.appendingPathComponent("time.json") }
    static var lock: URL { dir.appendingPathComponent("pult.lock") }
    static var replies: URL { dir.appendingPathComponent("replies.log") }
}

/// Пишет файл здоровья после каждого опроса. По нему видно снаружи, что пульт жив
/// и что именно он видит, без снимков экрана.
enum Health {
    static func write(_ payload: [String: Any]) {
        var p = payload
        p["time"] = ISO8601DateFormatter().string(from: Date())
        p["pid"] = ProcessInfo.processInfo.processIdentifier
        guard let data = try? JSONSerialization.data(withJSONObject: p, options: [.prettyPrinted, .sortedKeys]) else { return }
        atomicWrite(data, to: PultPaths.health)
    }

    static func rect(_ r: CGRect) -> [String: Double] {
        ["x": Double(r.minX), "y": Double(r.minY), "w": Double(r.width), "h": Double(r.height)]
    }
}

/// Запись через временный файл и переименование: читатель не увидит половину файла.
func atomicWrite(_ data: Data, to url: URL) {
    let tmp = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).tmp")
    do {
        try data.write(to: tmp, options: .atomic)
        _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp)
    } catch {
        try? data.write(to: url, options: .atomic)
    }
}

/// Не даём запустить второй пульт: два островка в одной чёлке спорили бы за место.
final class SingleInstanceLock {
    private var fd: Int32 = -1
    func acquire() -> Bool {
        fd = open(PultPaths.lock.path, O_CREAT | O_RDWR, 0o644)
        guard fd >= 0 else { return true }
        return flock(fd, LOCK_EX | LOCK_NB) == 0
    }
}
