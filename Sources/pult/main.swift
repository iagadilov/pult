import AppKit
import PultCore

// Pult: a notch control panel for Claude Code sessions.
//   pult                    starts the island in the notch
//   pult --dump             prints everything Pult sees as one JSON
//   pult --summary          the status page as plain text
//   pult --frames           prints the frames of the notch and the island
//   pult --snapshot <dir>   draws the UI views to PNG with made-up data
//   pult --snapshot-glass <dir>  the same for glass: real windows below the wallpaper, not visible on screen
//   pult --selftest         edits goals and tasks in memory, without a window or the marks file
//   pult --send <command>   a command for the running Pult: toggle, expand, collapse, poll, map, goals.
//                           With the file ~/.session-pult/debug also: peek, hover, newgoal, undo,
//                           tab:<tab>, key:<key>, type:<text>, newtask:<goal>, rmgoal:<goal>, open:<session id>.
//                           Those open the panel on top of the screen.

let arguments = Array(CommandLine.arguments.dropFirst())

// pult --dump: prints everything Pult sees as one JSON. Changes nothing.
if arguments.contains("--dump") {
    let sources = LiveSources()
    let snapshot = buildSnapshot(sources.load())
    FileHandle.standardOutput.write(snapshot.json())
    FileHandle.standardOutput.write(Data("\n".utf8))
    exit(0)
}

// pult --summary: the same status page as in the panel, as plain text. Changes nothing.
if arguments.contains("--summary") {
    let overlay = OverlayStore(url: PultPaths.state).load()
    Lang.chosen = Lang.resolve(arguments: arguments, saved: overlay.language)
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

// Top-level code already runs on the main thread, tell the compiler so.
MainActor.assumeIsolated {
    // Language of snapshots and the self-test: Russian by default, `--lang en` draws the English look.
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
