import AppKit
import SwiftUI
import PultCore

/// Made-up sessions for snapshots and a first look at the UI. There are no real names here.
enum Demo {
    static func make(now: Date) -> (Snapshot, Overlay) {
        func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }
        func s(_ id: String, _ title: String, _ state: SessionState, _ text: String?, _ minutes: Double,
               place: Place = .app, folder: String = "studio", live: Bool = false, done: Bool = false) -> SessionInfo {
            SessionInfo(
                id: place == .app ? "local_" + id : "cli-" + id,
                appId: place == .app ? "local_" + id : nil, cliSessionId: "cli-" + id,
                bgId: place == .background ? "ab12cd34" : nil, title: title,
                cwd: "/Users/demo/Developer/" + folder, folder: folder, place: place,
                live: live, liveStatus: live ? (state == .working ? "busy" : "waiting") : nil,
                state: state, text: text, textIsRequest: state == .waiting || state == .tail,
                since: ago(minutes), lastActivity: ago(minutes), parentAppId: nil,
                summaryCategory: done ? "completed" : (state == .tail ? "blocked" : nil)
            )
        }
        let sessions = [
            s("w1", L("Сбор отзывов для лендинга", "Collect reviews for the landing page"), .waiting, L("ждёт разрешения на действие", "waiting for permission"), 2900, place: .background, folder: "reviews", live: true),
            s("w2", L("Карточка кофейни на картах", "Coffee shop map listing"), .waiting, L("Какой адрес указать: Абая 10 или другой?", "Which address: 10 Main St or another one?"), 2400),
            s("w3", L("Сценарий ролика про доставку", "Delivery video script"), .waiting, L("Какое слово ставим в призыв: МЕНЮ или ДОСТАВКА?", "Which keyword for the call to action: MENU or DELIVERY?"), 900),
            s("w4", L("Черновик письма поставщикам", "Draft email to suppliers"), .waiting, L("Напиши «да» или что поправить в черновике: тон, срок оплаты, подпись.", "Say “yes” or what to change in the draft: tone, payment terms, signature."), 300),
            s("w5", L("Таблица расходов за ноябрь", "November expense sheet"), .waiting, L("Удалить пустые строки и дубли, включая лист «Архив»?", "Delete empty rows and duplicates, including the Archive sheet?"), 95),
            s("w6", L("Баннеры к распродаже", "Sale banners"), .waiting, L("Какой вариант ближе: светлый или тёмный?", "Which one is closer: light or dark?"), 40),
            s("w7", L("Импорт клиентов из старой базы", "Import customers from the old database"), .waiting, L("Сделать?", "Go ahead?"), 12, place: .terminal, folder: "crm-import", live: true),
            s("t1", L("Счёт за хостинг", "Hosting invoice"), .tail, L("напиши «оплатил» после оплаты счёта", "say “paid” once the invoice is paid"), 2000),
            s("t2", L("Фото для каталога", "Catalog photos"), .tail, L("прислать 6 фото блюд на белом фоне", "send 6 dish photos on a white background"), 700),
            s("t3", L("Вакансия бариста", "Barista job post"), .tail, L("выбрать один из трёх текстов вакансии", "pick one of three job post drafts"), 180),
            s("r1", L("Перенос сайта на новый сервер", "Move the site to a new server"), .working, nil, 6, live: true),
            s("r2", L("Разбор рекламы за неделю", "Weekly ads review"), .working, nil, 3, live: true),
            s("r3", L("Тесты формы заказа", "Order form tests"), .working, nil, 1, place: .terminal, folder: "shop", live: true),
            s("u1", L("Меню на зиму: вёрстка", "Winter menu layout"), .unseen, L("вёрстка готова, ссылка на предпросмотр внутри", "layout is ready, preview link inside"), 150, done: true),
            s("u2", L("Отчёт по выручке", "Revenue report"), .unseen, L("отчёт за декабрь собран, итог 4,2 млн", "December report is ready, total 42k"), 400, done: true),
            s("o1", L("Идеи для сторис", "Story ideas"), .other, L("12 идей, 3 помечены как сильные", "12 ideas, 3 marked as strong"), 1500, done: true),
            s("o2", L("Договор аренды: правки", "Lease agreement edits"), .other, L("правки внесены, файл в папке", "edits are in, file is in the folder"), 3000, done: true),
        ]
        var overlay = Overlay()
        overlay.goals = [L("Продажи", "Sales"), L("Контент", "Content"), L("Сайт и сервер", "Website"), L("Финансы", "Finance")]
        overlay.focusId = "local_r1"
        overlay.goalOf = [
            "local_w2": L("Продажи", "Sales"), "local_w4": L("Продажи", "Sales"), "cli-w7": L("Продажи", "Sales"), "cli-w1": L("Продажи", "Sales"),
            "local_w3": L("Контент", "Content"), "local_w6": L("Контент", "Content"), "local_t2": L("Контент", "Content"), "local_o1": L("Контент", "Content"),
            "local_r1": L("Сайт и сервер", "Website"), "cli-r3": L("Сайт и сервер", "Website"), "local_u1": L("Сайт и сервер", "Website"),
            "local_t1": L("Финансы", "Finance"), "local_w5": L("Финансы", "Finance"), "local_u2": L("Финансы", "Finance"),
        ]
        overlay.goals.append(L("Запустить доставку", "Launch delivery"))
        overlay.addTask(goal: L("Продажи", "Sales"), title: L("Отправить письмо трём поставщикам", "Email three suppliers"), now: ago(300), id: "d1")
        overlay.addTask(goal: L("Продажи", "Sales"), title: L("Обновить карточку на картах", "Update the map listing"), now: ago(280), id: "d2")
        overlay.addTask(goal: L("Продажи", "Sales"), title: L("Собрать отзывы для лендинга", "Collect landing page reviews"), now: ago(260), id: "d3")
        overlay.addTask(goal: L("Продажи", "Sales"), title: L("Перенести клиентов из старой базы", "Migrate customers from the old database"), now: ago(200), id: "d4")
        overlay.toggleTask("d3", now: ago(60))
        overlay.addTask(goal: L("Контент", "Content"), title: L("Снять ролик про доставку", "Shoot the delivery video"), now: ago(500), id: "d5")
        overlay.addTask(goal: L("Контент", "Content"), title: L("Выбрать баннер к распродаже", "Pick a sale banner"), now: ago(400), id: "d6")
        overlay.toggleTask("d6", now: ago(30))
        overlay.addTask(goal: L("Финансы", "Finance"), title: L("Оплатить хостинг", "Pay for hosting"), now: ago(900), id: "d7")
        overlay.addTask(goal: L("Запустить доставку", "Launch delivery"), title: L("Договор с курьерской службой", "Courier service contract"), now: ago(900), id: "d8")
        overlay.toggleTask("d8", now: ago(700))
        overlay.setGoalDone(L("Запустить доставку", "Launch delivery"), true, now: ago(600))
        overlay.assignGoalColors()
        return (Snapshot(generatedAt: now, sessions: sessions), overlay)
    }

    @MainActor
    static func addTime(_ model: IslandModel) {
        for (goal, minutes) in zip(model.overlay.goals, [80.0, 35, 12]) {
            model.timeLog.add(goal: goal, seconds: minutes * 60, now: model.now, focus: nil)
        }
    }

    /// Focus on the first goal: 11 of 25 minutes have passed, nine of them on the goal.
    @MainActor
    static func addFocus(_ model: IslandModel) {
        let goal = model.overlay.goals[0]
        model.overlay.startFocus(on: goal, minutes: 25, now: model.now.addingTimeInterval(-11 * 60))
        model.timeLog.add(goal: goal, seconds: 9 * 60 + 5, now: model.now, focus: model.overlay.goalFocus)
    }

    @MainActor
    static func model(mode: IslandMode, tab: PanelTab = .waiting) -> IslandModel {
        let now = Date()
        let (snap, overlay) = make(now: now)
        let model = IslandModel()
        model.overlay = overlay
        model.allSessions = snap.sessions
        model.byId = Dictionary(snap.sessions.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        model.commonFolder = "studio"
        model.now = now
        model.setBoard(makeBoard(snapshot: snap, overlay: overlay, now: now), force: true)
        model.tab = tab
        model.peekText = L("Баннеры к распродаже: Какой вариант ближе: светлый или тёмный?", "Sale banners: Which one is closer: light or dark?")
        let geo = NotchGeometry.make(
            screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            safeTop: 32, leftAuxWidth: 663, rightAuxWidth: 664, fallbackHeight: 24
        )
        model.geometry = geo
        model.layout = islandLayout(geometry: geo, mode: mode, metrics: model.metrics)
        model.mode = mode
        return model
    }
}

/// `pult --snapshot <folder>`: draws the island views and the map to PNG with made-up data.
@MainActor
enum Snapshotter {
    static func run(directory: String) {
        let dir = URL(fileURLWithPath: directory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)

        let shots: [(String, IslandMode, PanelTab)] = [
            ("1-collapsed", .collapsed, .waiting), ("2-peek", .peek, .waiting),
            ("3-expanded-waiting", .expanded, .waiting), ("4-expanded-tails", .expanded, .tails),
            ("5-expanded-working", .expanded, .working), ("8-expanded-keyboard", .expanded, .waiting),
            ("9-goals", .expanded, .goals), ("10-goals-open", .expanded, .goals),
            ("11-goals-new", .expanded, .goals), ("12-goals-empty", .expanded, .goals),
            ("13-goals-done-toast", .expanded, .goals), ("14-no-focus-empty", .expanded, .waiting),
            ("15-goals-new-goal-long", .expanded, .goals), ("16-summary", .expanded, .summary),
            ("17-focus", .expanded, .goals), ("18-focus-nudge", .peek, .waiting),
        ]
        for (name, mode, tab) in shots {
            let model = Demo.model(mode: mode, tab: tab)
            switch name {
            case "8-expanded-keyboard":
                model.keyboardMode = true
                model.selection = 1
            case "16-summary":
                Demo.addTime(model)
            case "17-focus":
                Demo.addTime(model)
                Demo.addFocus(model)
            case "18-focus-nudge":
                model.peekText = L("Держим «Продажи», ещё 14 мин", "Holding “Sales”, 14 min left")
                model.peekActions = [PeekAction(title: L("Вернуться", "Go back")) {},
                                     PeekAction(title: L("Сменить фокус", "Switch")) {}]
            case "10-goals-open":
                model.expandedGoal = L("Продажи", "Sales")
            case "11-goals-new":
                model.keyboardMode = true
                model.expandedGoal = L("Контент", "Content")
                model.editing = .newTask(goal: L("Контент", "Content"))
                model.draft = L("Написать 5 подписей к роликам", "Write 5 video captions")
            case "12-goals-empty":
                model.overlay.goals = []
                model.overlay.tasks = []
                model.overlay.goalsDone = [:]
                model.overlay.focusId = nil
                model.setBoard(makeBoard(snapshot: Snapshot(generatedAt: model.now, sessions: model.allSessions),
                                         overlay: model.overlay, now: model.now), force: true)
            case "13-goals-done-toast":
                model.showDoneGoals = true
                model.flash(L("Удалил цель «Склад» с задачами и привязками сессий", "Deleted goal “Warehouse” with its tasks and session links"), actionTitle: L("Вернуть", "Undo")) {}
            case "15-goals-new-goal-long":
                for name in [L("Найм", "Hiring"), L("Бухгалтерия", "Accounting"), L("Реклама", "Ads"), L("Поставщики", "Suppliers"), L("Ремонт зала", "Renovation"), L("Обучение команды", "Team training"), L("Сайт", "Site")] {
                    model.overlay.addGoal(name)
                }
                model.overlay.focusId = nil
                model.keyboardMode = true
                model.editing = .newGoal
                model.draft = L("Открыть вторую точку", "Open a second location")
            case "14-no-focus-empty":
                model.overlay.focusId = nil
                model.setBoard(Board(), force: true)
            default:
                break
            }
            guard let layout = model.layout else { continue }
            let stage = CGSize(width: max(layout.panel.width + 120, 680), height: layout.panel.height + 60)
            let view = ZStack(alignment: .top) {
                LinearGradient(colors: [Color(white: 0.62), Color(white: 0.42)], startPoint: .top, endPoint: .bottom)
                // The menu bar and the notch itself, to show how the island joins them.
                Color(white: 0.88).opacity(0.55).frame(height: layout.notchLocal.height)
                IslandRootView(model: model)
                    .frame(width: layout.panel.width, height: layout.panel.height)
                UnevenRoundedRectangle(bottomLeadingRadius: 9, bottomTrailingRadius: 9, style: .continuous)
                    .fill(Color.black)
                    .frame(width: layout.notchLocal.width, height: layout.notchLocal.height)
            }
            .frame(width: stage.width, height: stage.height, alignment: .top)
            write(view, size: stage, dark: true, to: dir.appendingPathComponent(name + ".png"))
        }

        for dark in [false, true] {
            let model = Demo.model(mode: .collapsed)
            let size = CGSize(width: 980, height: 700)
            write(GoalMapView(model: model).frame(width: size.width, height: size.height),
                  size: size, dark: dark, to: dir.appendingPathComponent(dark ? "7-map-dark.png" : "6-map-light.png"))
        }
        print(L("Снимки в \(dir.path)", "Snapshots in \(dir.path)"))
    }

    private static func write<V: View>(_ view: V, size: CGSize, dark: Bool, to url: URL) {
        let host = NSHostingView(rootView: view)
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.isReleasedWhenClosed = false
        window.contentView = host
        // A window outside all screens: it is drawn but not visible.
        window.setFrameOrigin(NSPoint(x: -30000, y: -30000))
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        host.layoutSubtreeIfNeeded()
        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: rep)
            if let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: url)
            }
        }
        window.orderOut(nil)
    }
}

/// `pult --snapshot-glass <folder>`: snapshots of the glass. A plain snapshot does not draw background blur:
/// the window server computes it. So these are real windows, but below the wallpaper where nobody sees them.
@MainActor
enum GlassShots {
    private typealias Capture = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?

    static func run(directory: String) {
        let dir = URL(fileURLWithPath: directory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        guard let screen = NSScreen.notchHome,
              let symbol = dlsym(dlopen(nil, RTLD_NOW), "CGWindowListCreateImageFromArray") else {
            print(L("Снять окна не получилось", "Could not capture windows"))
            return
        }
        let capture = unsafeBitCast(symbol, to: Capture.self)
        let below = Int(CGWindowLevelForKey(.desktopWindow)) - 10
        let backs: [(String, AnyView)] = [
            ("white", AnyView(Color.white)),
            ("page", AnyView(PageBackdrop())),
            ("photo", AnyView(LinearGradient(colors: [.orange, .pink, .purple, .blue], startPoint: .topLeading, endPoint: .bottomTrailing))),
            ("dark", AnyView(Color(white: 0.11))),
        ]
        let views: [(String, PanelTab, Bool)] = [("waiting", .waiting, false), ("goals", .goals, false), ("summary", .summary, false), ("waiting-old-macos", .waiting, true)]
        for (viewName, tab, fallback) in views {
            GlassLayer.forceFallback = fallback
            for (backName, back) in backs {
                let model = Demo.model(mode: .expanded, tab: tab)
                model.selection = tab == .waiting ? 2 : nil
                if tab != .waiting { Demo.addTime(model) }
                if tab == .goals { Demo.addFocus(model) }
                guard let layout = model.layout else { continue }
                let stage = CGSize(width: layout.panel.width + 120, height: layout.panel.height + 50)
                let origin = NSPoint(x: screen.frame.midX - stage.width / 2, y: screen.frame.midY - stage.height / 2)
                let backWindow = window(AnyView(back.frame(width: stage.width, height: stage.height)),
                                        frame: NSRect(origin: origin, size: stage), level: below)
                let panelFrame = NSRect(x: origin.x + 60, y: origin.y + stage.height - layout.panel.height,
                                        width: layout.panel.width, height: layout.panel.height)
                let panel = window(AnyView(IslandRootView(model: model)), frame: panelFrame, level: below + 1)
                RunLoop.main.run(until: Date().addingTimeInterval(0.7))
                let ids = [panel.windowNumber, backWindow.windowNumber].map { UnsafeRawPointer(bitPattern: $0) }
                let array = ids.withUnsafeBufferPointer { buffer -> CFArray? in
                    let raw = UnsafeMutablePointer(mutating: buffer.baseAddress)
                    return raw?.withMemoryRebound(to: UnsafeRawPointer?.self, capacity: ids.count) {
                        CFArrayCreate(nil, $0, ids.count, nil)
                    }
                }
                if let array, let image = capture(.null, array, 0)?.takeRetainedValue(),
                   let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) {
                    try? png.write(to: dir.appendingPathComponent("glass-\(viewName)-\(backName).png"))
                }
                panel.orderOut(nil)
                backWindow.orderOut(nil)
            }
        }
        GlassLayer.forceFallback = false
        print(L("Снимки стекла в \(dir.path)", "Glass snapshots in \(dir.path)"))
    }

    private static func window(_ view: AnyView, frame: NSRect, level: Int) -> NSWindow {
        let w = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false
        w.hidesOnDeactivate = false
        w.isReleasedWhenClosed = false
        w.ignoresMouseEvents = true
        w.appearance = NSAppearance(named: .darkAqua)
        w.level = NSWindow.Level(rawValue: level)
        w.contentView = NSHostingView(rootView: view)
        w.setFrame(frame, display: true)
        w.orderFrontRegardless()
        return w
    }
}

/// A light page with dark text: the hardest background for the glass.
private struct PageBackdrop: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.white
            VStack(alignment: .leading, spacing: 7) {
                ForEach(0..<26, id: \.self) { i in
                    Text(String(repeating: i % 5 == 0 ? L("Заголовок раздела ", "Section heading ") : L("обычный текст страницы ", "plain page text "), count: 5))
                        .font(.system(size: i % 5 == 0 ? 18 : 12, weight: i % 5 == 0 ? .bold : .regular))
                        .foregroundStyle(i % 7 == 3 ? Color.blue : Color.black)
                        .lineLimit(1)
                }
            }
            .padding(10)
        }
    }
}
