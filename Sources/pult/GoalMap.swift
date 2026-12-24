import AppKit
import SwiftUI
import PultCore

/// A regular window with the map: goals, their counters and sessions.
@MainActor
final class GoalMapWindow {
    private var window: NSWindow?
    private let model: IslandModel

    init(model: IslandModel) { self.model = model }

    func show() {
        if window == nil {
            let w = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 980, height: 700),
                styleMask: [.titled, .closable, .resizable, .miniaturizable],
                backing: .buffered, defer: false
            )
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: GoalMapView(model: model))
            w.center()
            w.setFrameAutosaveName("PultGoalMap")
            window = w
        }
        window?.title = L("Пульт: карта по целям", "Pult: goal map")
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct GoalMapView: View {
    @ObservedObject var model: IslandModel
    @State private var newGoal = ""

    var body: some View {
        let columns = model.goalColumns()
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("Карта по целям", "Goal map")).font(.system(size: 17, weight: .semibold))
                    Text(L("Клик по сессии открывает её. Цель меняется кнопкой справа от названия.", "Click a session to open it. Change its goal with the button next to the title."))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                TextField(L("Новая цель", "New goal"), text: $newGoal)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 190)
                    .onSubmit(add)
                Button(L("Добавить", "Add"), action: add)
                    .disabled(newGoal.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)

            Divider()

            ScrollView {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 300), spacing: 12, alignment: .top)],
                    alignment: .leading, spacing: 12
                ) {
                    ForEach(columns) { column in
                        GoalCard(model: model, column: column)
                    }
                }
                .padding(16)
            }
        }
        .frame(minWidth: 660, minHeight: 420)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .bottom) {
            // The same message as in the panel: a deleted goal can be restored from here too.
            if let t = model.toast {
                ToastView(text: t, actionTitle: model.toastActionTitle) { model.runToastAction() }
                    .shadow(color: .black.opacity(0.25), radius: 10, y: 3)
                    .padding(.bottom, 18)
            }
        }
    }

    private func add() {
        model.addGoal(newGoal)
        newGoal = ""
    }
}

struct GoalCard: View {
    @ObservedObject var model: IslandModel
    let column: GoalColumn
    @State private var showAll = false
    private let cap = 7

    var body: some View {
        let shown = showAll ? column.sessions : Array(column.sessions.prefix(cap))
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                if !column.isPile {
                    Circle().fill(model.goalColor(column.name)).frame(width: 7, height: 7)
                }
                Text(column.name)
                    .font(.system(size: 14, weight: .semibold))
                    .strikethrough(column.isDone)
                    .foregroundStyle(column.isPile || column.isDone ? .secondary : .primary)
                if column.isDone {
                    Text(L("закрыта", "done")).font(.system(size: 10.5)).foregroundStyle(.tertiary)
                }
                Spacer()
                Text("\(column.sessions.count)")
                    .font(.system(size: 12, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            let progress = model.overlay.taskProgress(of: column.name)
            if progress.total > 0 {
                Text(L("Задачи: сделано \(progress.done) из \(progress.total)", "Tasks: \(progress.done) of \(progress.total) done"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            // One line if it fits, otherwise two. The length depends on the language and the numbers.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { waitingCounters; workCounters }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 10) { waitingCounters }
                    HStack(spacing: 10) { workCounters }
                }
            }
            if column.sessions.isEmpty {
                Text(column.isPile ? L("Всё разложено по целям.", "Everything is sorted by goal.") : L("Сессий нет.", "No sessions."))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.tertiary)
                    .padding(.vertical, 4)
            } else {
                Divider()
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(shown) { s in
                        MapRow(model: model, session: s)
                    }
                }
                if column.sessions.count > shown.count {
                    Button(L("ещё \(column.sessions.count - shown.count)", "\(column.sessions.count - shown.count) more")) { showAll = true }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                } else if showAll, column.sessions.count > cap {
                    Button(L("свернуть", "less")) { showAll = false }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
        .opacity(column.isDone ? 0.6 : 1)
        .contextMenu {
            if !column.isPile {
                if column.isDone {
                    Button(L("Вернуть в работу", "Reopen")) { model.setGoalDone(column.name, false) }
                } else {
                    Button(L("Закрыть цель", "Mark goal done")) { model.setGoalDone(column.name, true) }
                }
                Button(L("Удалить цель «\(column.name)»", "Delete goal “\(column.name)”"), role: .destructive) { model.removeGoal(column.name) }
            }
        }
    }

    @ViewBuilder private var waitingCounters: some View {
        MapCounter(label: column.waiting == 1 ? L("ждёт", "waiting") : L("ждут", "waiting"), value: column.waiting, color: Palette.wait)
        MapCounter(label: TextTools.plural(column.tails, L("хвост", "loose end"), L("хвоста", "loose ends"), L("хвостов", "loose ends")), value: column.tails, color: Palette.tail)
    }

    @ViewBuilder private var workCounters: some View {
        MapCounter(label: column.working == 1 ? L("идёт", "running") : L("идут", "running"), value: column.working, color: Palette.work)
        MapCounter(label: L("сделано за 7 дн", "done in 7 days"), value: column.done7, color: Palette.done)
    }
}

struct MapCounter: View {
    var label: String
    var value: Int
    var color: Color

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(value == 0 ? Color.secondary.opacity(0.35) : color).frame(width: 6, height: 6)
            Text("\(value) \(label)")
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundStyle(value == 0 ? .tertiary : .secondary)
                .lineLimit(1)
                .fixedSize()
        }
    }
}

struct MapRow: View {
    @ObservedObject var model: IslandModel
    let session: SessionInfo
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 7) {
            Circle().fill(session.state.color).frame(width: 7, height: 7)
            Text(session.title)
                .font(.system(size: 12))
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(TextTools.age(since: session.since ?? session.lastActivity, now: model.now))
                .font(.system(size: 10.5))
                .monospacedDigit()
                .foregroundStyle(.tertiary)
            Menu {
                let current = model.goal(of: session)
                ForEach(model.overlay.goals.filter { !model.overlay.isGoalDone($0) || $0 == current }, id: \.self) { g in
                    Button((current == g ? "✓ " : "") + g) { model.setGoal(session, g) }
                }
                Divider()
                Button(L("Без цели", "No goal")) { model.setGoal(session, nil) }
                Divider()
                Button(L("Закрыто: убрать из пульта", "Done: remove from Pult")) { model.close(session) }
            } label: {
                Image(systemName: "tag").font(.system(size: 10.5)).frame(width: 20, height: 18)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .foregroundStyle(.secondary)
            .help(L("Перенести в другую цель", "Move to another goal"))
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(hovering ? Color.primary.opacity(0.07) : Color.clear))
        .contentShape(Rectangle())
        .onTapGesture { model.open(session) }
        .onHover { hovering = $0 }
        .help([session.state.label, session.text].compactMap { $0 }.joined(separator: ": "))
    }
}
