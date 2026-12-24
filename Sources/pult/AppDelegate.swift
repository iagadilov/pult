import AppKit
import PultCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let lock = SingleInstanceLock()
    private var model: IslandModel!
    private var island: IslandController!
    private var engine: Engine!
    private var hotKey: HotKey?

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard lock.acquire() else {
            FileHandle.standardError.write(Data(L("Пульт уже запущен.\n", "Pult is already running.\n").utf8))
            NSApp.terminate(nil)
            return
        }
        model = IslandModel()
        island = IslandController(model: model)
        engine = Engine(model: model, island: island)
        hotKey = HotKey { [weak self] in
            Task { @MainActor in self?.model.toggle() }
        }
        engine.hotKeyRegistered = hotKey?.isRegistered ?? false

        DistributedNotificationCenter.default().addObserver(
            forName: PultCommand.name, object: nil, queue: .main
        ) { [weak self] note in
            let command = note.object as? String ?? ""
            Task { @MainActor in self?.engine.handle(command: command) }
        }
        engine.start()
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.engine.saveTime() } }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
