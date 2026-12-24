import AppKit
import PultCore

// Пульт сессий Claude.
//   pult                    запускает островок в чёлке
//   pult --dump             печатает всё, что пульт видит, одним JSON
//   pult --summary          сводка по целям обычным текстом
//   pult --frames           печатает рамки чёлки и островка
//   pult --snapshot <папка> рисует виды интерфейса в PNG на выдуманных данных
//   pult --snapshot-glass <папка> то же для стекла: настоящие окна ниже обоев, на экране их не видно
//   pult --selftest         проходит правку целей и задач в памяти, без окна и без файла пометок
//   pult --send <команда>   команда работающему пульту: toggle, expand, collapse, poll, map, peek,
//                           hover (раскрыть как наведением), goals, newgoal, undo.
//                           Для проверки: tab:<вкладка>, key:<клавиша>, type:<текст>,
//                           newtask:<цель>, rmgoal:<цель>. Они раскрывают панель поверх экрана.

let arguments = Array(CommandLine.arguments.dropFirst())

// pult --dump: печатает всё, что пульт видит, одним JSON. Ничего не меняет.
if arguments.contains("--dump") {
    let sources = LiveSources()
    let snapshot = buildSnapshot(sources.load())
    FileHandle.standardOutput.write(snapshot.json())
    FileHandle.standardOutput.write(Data("\n".utf8))
    exit(0)
}

// pult --summary: та же сводка по целям, что в панели, обычным текстом. Ничего не меняет.
if arguments.contains("--summary") {
    let overlay = OverlayStore(url: PultPaths.state).load()
    Lang.chosen = overlay.language
    let snapshot = buildSnapshot(LiveSources().load())
    let time = (try? Data(contentsOf: PultPaths.time)).flatMap(TimeLog.decode) ?? TimeLog()
    let now = Date()
    let summary = StatusSummary.make(
        board: makeBoard(snapshot: snapshot, overlay: overlay, now: now), overlay: overlay,
        byId: Dictionary(snapshot.sessions.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }), time: time, now: now)
    let clock = DateFormatter()
    clock.dateFormat = "dd.MM, HH:mm"
    print(summary.plainText(clock: clock.string(from: now)))
    exit(0)
}

if let i = arguments.firstIndex(of: "--send") {
    let command = arguments.indices.contains(i + 1) ? arguments[i + 1] : ""
    guard PultCommand.isValid(command) else {
        print("Commands: \(PultCommand.everyday.joined(separator: ", "))")
        exit(2)
    }
    if !PultCommand.everyday.contains(command),
       !FileManager.default.fileExists(atPath: PultPaths.dir.appendingPathComponent("debug").path) {
        print("Ignored: test commands need the file ~/.session-pult/debug")
        exit(3)
    }
    DistributedNotificationCenter.default().postNotificationName(
        PultCommand.name, object: command, userInfo: nil, deliverImmediately: true)
    exit(0)
}

// Код верхнего уровня и так идёт на главном потоке, говорим об этом компилятору.
MainActor.assumeIsolated {
    // Язык снимков и самопроверки: по умолчанию русский, `--lang en` рисует английский вид.
    if let i = arguments.firstIndex(of: "--lang"), arguments.indices.contains(i + 1) {
        Lang.chosen = Lang(rawValue: arguments[i + 1]) ?? .ru
    } else if !arguments.isEmpty {
        Lang.chosen = .ru
    }
    if let i = arguments.firstIndex(of: "--snapshot-glass") {
        GlassShots.run(directory: arguments.indices.contains(i + 1) ? arguments[i + 1] : "out/snapshots")
        exit(0)
    }
    if let i = arguments.firstIndex(of: "--snapshot") {
        Snapshotter.run(directory: arguments.indices.contains(i + 1) ? arguments[i + 1] : "out/snapshots")
        exit(0)
    }
    if arguments.contains("--selftest") {
        _ = NSApplication.shared
        exit(SelfTest.run() ? 0 : 1)
    }
    if arguments.contains("--frames") {
        guard let screen = NSScreen.notchHome else {
            print("No screen found")
            exit(1)
        }
        let geo = screen.notchGeometry
        print("screen: \(screen.localizedName) \(geo.screenFrame)")
        print("notch: \(geo.notch) hardware: \(geo.hasNotch)")
        for mode in IslandMode.allCases {
            let layout = islandLayout(geometry: geo, mode: mode)
            print("\(mode.rawValue): window \(layout.panel)")
        }
        exit(0)
    }

    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
