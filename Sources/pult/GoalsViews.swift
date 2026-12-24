import AppKit
import SwiftUI
import PultCore

// The Goals tab: goals with checkboxes, each with its tasks and sessions inside.

struct GoalsView: View {
    @ObservedObject var model: IslandModel

    var body: some View {
        let stats = model.goalStats()
        let open = model.overlay.openGoals
        let done = model.overlay.doneGoals
        let tasksDone = model.overlay.tasks.filter(\.done).count
        let tasksAll = model.overlay.tasks.count

        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(summary(open: open.count, tasksDone: tasksDone, tasksAll: tasksAll))
                    .font(.system(size: 10.5))
                    .foregroundStyle(Palette.faint)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if model.keyboardMode, model.editing == nil {
                    Text(L("N новая · ↑↓ · Enter · Esc", "N new · ↑↓ · Enter · Esc"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(Palette.faint)
                        .lineLimit(1)
                        .fixedSize()
                        .help(L("N начинает новую цель, стрелки выбирают, Enter раскрывает цель, влево и вправо листают вкладки, Esc сворачивает", "N starts a new goal, arrows select, Enter expands a goal, left and right switch tabs, Esc closes"))
                }
                Button { model.beginEdit(.newGoal) } label: {
                    PillLabel(symbol: "plus", title: L("Цель", "Goal"), strong: true)
                }
                .buttonStyle(.plain)
                .help(L("Новая цель. Enter сохраняет, Esc отменяет", "New goal. Enter saves, Esc cancels"))
            }
            .padding(.leading, 8)
            .frame(height: 24)

            if open.isEmpty, done.isEmpty, model.editing != .newGoal {
                EmptyState(symbol: PanelTab.goals.emptySymbol,
                           text: L("Целей пока нет.\nЗапиши, чего добиваешься, и отмечай сделанное.", "No goals yet.\nWrite down what you are after and tick off what is done."),
                           actionTitle: L("Добавить цель", "Add a goal")) { model.beginEdit(.newGoal) }
            } else {
                ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(Array(open.enumerated()), id: \.element) { index, name in
                            GoalRow(model: model, name: name, stat: stats[name],
                                    selected: model.selection == index,
                                    isFirst: index == 0, isLast: index == open.count - 1)
                                .id(name)
                            if model.expandedGoal == name {
                                GoalBody(model: model, name: name, stat: stats[name])
                            }
                        }
                        // The field sits where the new goal will appear: right under the open goals.
                        if model.editing == .newGoal {
                            EditRow(model: model, placeholder: L("Новая цель", "New goal"), lead: AnyView(
                                Circle().strokeBorder(Palette.faint, lineWidth: 1.6).frame(width: 15, height: 15)
                            ))
                            .id(Self.newGoalField)
                        }
                        if !done.isEmpty {
                            MoreRow(title: (model.showDoneGoals ? L("Скрыть закрытые", "Hide done goals") : L("Закрытые цели", "Done goals")) + " · \(done.count)") {
                                model.showDoneGoals.toggle()
                            }
                            .padding(.top, 4)
                            if model.showDoneGoals {
                                ForEach(done, id: \.self) { name in
                                    DoneGoalRow(model: model, name: name)
                                }
                            }
                        }
                    }
                    .padding(.bottom, 4)
                }
                .onAppear { showNewGoalField(proxy) }
                .onChange(of: model.editing) { _, _ in showNewGoalField(proxy) }
                .onChange(of: open.count) { _, _ in showNewGoalField(proxy) }
                .onChange(of: model.selection) { _, picked in
                    if let picked, open.indices.contains(picked) { proxy.scrollTo(open[picked], anchor: .center) }
                }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private static let newGoalField = "pult.new-goal-field"

    /// Scrolls to the new goal field: in a long list it is below the visible part.
    private func showNewGoalField(_ proxy: ScrollViewProxy) {
        guard model.editing == .newGoal else { return }
        DispatchQueue.main.async { proxy.scrollTo(Self.newGoalField, anchor: .bottom) }
    }

    private func summary(open: Int, tasksDone: Int, tasksAll: Int) -> String {
        let goals = "\(open) " + TextTools.plural(open, L("цель", "goal"), L("цели", "goals"), L("целей", "goals")) + L(" в работе", " in progress")
        let spent = model.timeLog.total(on: model.now)
        return goals + (tasksAll > 0 ? L(" · задач сделано \(tasksDone) из \(tasksAll)", " · \(tasksDone) of \(tasksAll) tasks done") : "")
            + (spent >= 60 ? L(" · сегодня \(TextTools.duration(spent))", " · \(TextTools.duration(spent)) today") : "")
    }
}

/// A goal row: checkbox, name, counters of its sessions, how many tasks are done.
struct GoalRow: View {
    @ObservedObject var model: IslandModel
    let name: String
    let stat: GoalColumn?
    var selected = false
    var isFirst = false
    var isLast = false
    @State private var hovering = false

    var body: some View {
        let color = model.goalColor(name)
        let open = model.expandedGoal == name
        let progress = model.overlay.taskProgress(of: name)

        if model.editing == .renameGoal(name) {
            EditRow(model: model, placeholder: L("Название цели", "Goal name"), lead: AnyView(
                Circle().strokeBorder(color, lineWidth: 1.6).frame(width: 15, height: 15)
            ))
        } else {
            HStack(spacing: 8) {
                CheckCircle(color: color, done: false, help: L("Закрыть цель", "Mark goal done")) { model.setGoalDone(name, true) }

                Text(name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)

                if let stat {
                    HStack(spacing: 7) {
                        MiniCount(value: stat.waiting, color: Palette.wait, help: L("ждут ответа", "waiting for you"))
                        MiniCount(value: stat.tails, color: Palette.tail, help: L("хвосты", "loose ends"))
                        MiniCount(value: stat.working, color: Palette.work, help: L("работают", "running"))
                    }
                }

                Spacer(minLength: 4)

                let spent = model.timeLog.seconds(goal: name, on: model.now)
                if spent >= 60 {
                    Text(TextTools.duration(spent))
                        .font(.system(size: 10.5)).monospacedDigit().foregroundStyle(Palette.faint)
                        .lineLimit(1).fixedSize()
                        .help(L("Сегодня. ", "Today. ") + IslandModel.timeHint)
                }
                if progress.total > 0 {
                    TaskMeter(done: progress.done, total: progress.total, color: color)
                }

                Image(systemName: "chevron.right")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(Palette.faint)
                    .rotationEffect(.degrees(open ? 90 : 0))
                    .frame(width: 18, height: 22)
            }
            .clearTrailing(92, when: hovering)
            .padding(.vertical, 6)
            .padding(.horizontal, 8)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(selected ? Palette.picked : (hovering || open ? Palette.hover : Color.clear))
            )
            .contentShape(Rectangle())
            .onTapGesture { model.toggleGoal(name) }
            // Buttons lie over the right edge: the task bar and the arrow under them do not move.
            .overlay(alignment: .trailing) {
                if hovering {
                    HoverActions {
                        Menu { FocusMinutes(model: model, goal: name) } label: {
                            Image(systemName: "timer")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Palette.dim)
                                .frame(width: 23, height: 22)
                                .contentShape(Rectangle())
                        }
                        .menuStyle(.button)
                        .buttonStyle(.plain)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .help(L("Фокус на этой цели: 25 или 50 минут", "Focus on this goal: 25 or 50 minutes"))
                        IconButton(symbol: "plus", help: L("Добавить задачу", "Add a task")) { model.beginEdit(.newTask(goal: name)) }
                        IconButton(symbol: "pencil", help: L("Переименовать", "Rename")) { model.beginEdit(.renameGoal(name)) }
                        Menu {
                            Button(L("Добавить задачу", "Add a task")) { model.beginEdit(.newTask(goal: name)) }
                            Button(L("Переименовать", "Rename")) { model.beginEdit(.renameGoal(name)) }
                            Button(L("Закрыть цель", "Mark goal done")) { model.setGoalDone(name, true) }
                            Divider()
                            Button(L("Выше", "Move up")) { model.moveGoal(name, by: -1) }.disabled(isFirst)
                            Button(L("Ниже", "Move down")) { model.moveGoal(name, by: 1) }.disabled(isLast)
                            Divider()
                            Button(L("Удалить цель", "Delete goal"), role: .destructive) { model.removeGoal(name) }
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Palette.dim)
                                .frame(width: 23, height: 22)
                                .contentShape(Rectangle())
                        }
                        .menuStyle(.button)
                        .buttonStyle(.plain)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .help(L("Закрыть, передвинуть, удалить", "Mark done, move, delete"))
                    }
                }
            }
            .background(HoverReader { hovering = $0 })
            .contextMenu {
                Menu(L("Фокус", "Focus")) { FocusMinutes(model: model, goal: name) }
                Button(L("Добавить задачу", "Add a task")) { model.beginEdit(.newTask(goal: name)) }
                Button(L("Переименовать", "Rename")) { model.beginEdit(.renameGoal(name)) }
                Button(L("Закрыть цель", "Mark goal done")) { model.setGoalDone(name, true) }
                Divider()
                Button(L("Удалить цель", "Delete goal"), role: .destructive) { model.removeGoal(name) }
            }
        }
    }
}

/// An expanded goal: tasks, the new task field and the sessions that work for it.
struct GoalBody: View {
    @ObservedObject var model: IslandModel
    let name: String
    let stat: GoalColumn?
    private let sessionCap = 3

    var body: some View {
        let color = model.goalColor(name)
        let tasks = model.overlay.tasks(of: name)
        let sessions = stat?.sessions ?? []

        VStack(alignment: .leading, spacing: 0) {
            ForEach(tasks) { task in
                if model.editing == .renameTask(id: task.id) {
                    EditRow(model: model, placeholder: L("Задача", "Task"), small: true, lead: AnyView(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(Palette.faint, lineWidth: 1.4).frame(width: 14, height: 14)
                    ))
                } else {
                    TaskRow(model: model, task: task, color: color)
                }
            }

            if model.editing == .newTask(goal: name) {
                EditRow(model: model, placeholder: L("Новая задача", "New task"), small: true, lead: AnyView(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .strokeBorder(Palette.faint, lineWidth: 1.4).frame(width: 14, height: 14)
                ))
            } else {
                AddTaskRow { model.beginEdit(.newTask(goal: name)) }
            }

            if !sessions.isEmpty {
                Text(L("Сессии · \(sessions.count)", "Sessions · \(sessions.count)"))
                    .font(.system(size: 10, weight: .semibold))
                    .textCase(.uppercase)
                    .kerning(0.4)
                    .foregroundStyle(Palette.faint)
                    .padding(.horizontal, 8)
                    .padding(.top, 7)
                    .padding(.bottom, 2)
                ForEach(sessions.prefix(sessionCap)) { s in
                    GoalSessionRow(model: model, session: s)
                }
                if sessions.count > sessionCap {
                    MoreRow(title: L("Ещё \(sessions.count - sessionCap) в карте", "\(sessions.count - sessionCap) more on the map")) { model.onOpenMap?() }
                }
            }
        }
        .padding(.leading, 23)
        .padding(.bottom, 6)
        .overlay(alignment: .leading) {
            // A vertical thread in the goal color: shows that the rows below belong to it.
            RoundedRectangle(cornerRadius: 1).fill(color.opacity(0.35))
                .frame(width: 2)
                .padding(.leading, 14.5)
                .padding(.bottom, 8)
        }
    }
}

struct TaskRow: View {
    @ObservedObject var model: IslandModel
    let task: GoalTask
    let color: Color
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            CheckSquare(color: color, done: task.done)
            Text(task.title)
                .font(.system(size: 12))
                .strikethrough(task.done, color: Palette.faint)
                .foregroundStyle(task.done ? Palette.faint : Palette.ink.opacity(0.9))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            HStack(spacing: 0) {
                if hovering {
                    IconButton(symbol: "pencil", help: L("Изменить текст", "Edit text")) { model.beginEdit(.renameTask(id: task.id)) }
                    IconButton(symbol: "xmark", help: L("Удалить задачу", "Delete task")) { model.removeTask(task.id) }
                }
            }
            .frame(width: 46, height: 22, alignment: .trailing)
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 8)
        .frame(minHeight: 28)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hovering ? Palette.hover : Color.clear))
        .contentShape(Rectangle())
        .onTapGesture { model.toggleTask(task.id) }
        .background(HoverReader { hovering = $0 })
        .help(task.done ? L("Клик снимает галочку", "Click to untick") : L("Клик отмечает сделанным", "Click to mark done"))
    }
}

struct AddTaskRow: View {
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "plus")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 14, height: 14)
                Text(L("Задача", "Task")).font(.system(size: 12))
                Spacer(minLength: 0)
            }
            .foregroundStyle(hovering ? Palette.ink : Palette.faint)
            .padding(.horizontal, 8)
            .frame(minHeight: 28)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hovering ? Palette.hover : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(HoverReader { hovering = $0 })
    }
}

/// A session inside a goal: a short row, click to open.
struct GoalSessionRow: View {
    @ObservedObject var model: IslandModel
    let session: SessionInfo
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            StateGlyph(session: session).frame(width: 14)
            Text(session.title)
                .font(.system(size: 12))
                .foregroundStyle(Palette.ink.opacity(0.88))
                .lineLimit(1)
            if session.textIsRequest, let text = session.text {
                Text(text)
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.faint)
                    .lineLimit(1)
                    .layoutPriority(-1)
            }
            Spacer(minLength: 4)
            Text(TextTools.age(since: session.since ?? session.lastActivity, now: model.now))
                .font(.system(size: 10.5))
                .monospacedDigit()
                .foregroundStyle(Palette.faint)
                .fixedSize()
        }
        .padding(.horizontal, 8)
        .frame(minHeight: 26)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hovering ? Palette.hover : Color.clear))
        .contentShape(Rectangle())
        .onTapGesture { model.open(session) }
        .background(HoverReader { hovering = $0 })
        .help(session.state.label)
    }
}

struct DoneGoalRow: View {
    @ObservedObject var model: IslandModel
    let name: String
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 14))
                .foregroundStyle(Palette.done.opacity(0.7))
                .frame(width: 15, height: 15)
            Text(name)
                .font(.system(size: 12.5))
                .strikethrough(true, color: Palette.faint)
                .foregroundStyle(Palette.faint)
                .lineLimit(1)
            Spacer(minLength: 4)
            ZStack(alignment: .trailing) {
                if let at = model.overlay.goalsDone[name] {
                    Text(IslandModel.day.string(from: at))
                        .font(.system(size: 10.5))
                        .foregroundStyle(Palette.ghost)
                        .padding(.trailing, 3)
                        .opacity(hovering ? 0 : 1)
                }
                if hovering {
                    HStack(spacing: 0) {
                        IconButton(symbol: "arrow.uturn.backward", help: L("Вернуть в работу", "Reopen")) { model.setGoalDone(name, false) }
                        IconButton(symbol: "trash", help: L("Удалить цель", "Delete goal")) { model.removeGoal(name) }
                    }
                }
            }
            .frame(width: 60, height: 22, alignment: .trailing)
        }
        .padding(.horizontal, 8)
        .frame(minHeight: 28)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hovering ? Palette.hover : Color.clear))
        .background(HoverReader { hovering = $0 })
    }
}

// MARK: details

/// Round checkbox of a goal. On hover it shows what a click will do.
struct CheckCircle: View {
    var color: Color
    var done: Bool
    var help: String
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().strokeBorder(color, lineWidth: 1.6)
                if hovering || done {
                    Image(systemName: "checkmark")
                        .font(.system(size: 7.5, weight: .heavy))
                        .foregroundStyle(color)
                }
            }
            .frame(width: 15, height: 15)
            .frame(width: 21, height: 22)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(width: 15, height: 22)
        .background(HoverReader { hovering = $0 })
        .help(help)
    }
}

/// Square checkbox of a task.
struct CheckSquare: View {
    var color: Color
    var done: Bool

    var body: some View {
        ZStack {
            if done {
                RoundedRectangle(cornerRadius: 4, style: .continuous).fill(color.opacity(0.85))
                Image(systemName: "checkmark")
                    .font(.system(size: 8, weight: .heavy))
                    .foregroundStyle(Color.black)
            } else {
                RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Palette.faint, lineWidth: 1.4)
            }
        }
        .frame(width: 14, height: 14)
    }
}

/// A small counter of the goal's sessions. Zeros are hidden.
struct MiniCount: View {
    var value: Int
    var color: Color
    var help: String

    var body: some View {
        if value > 0 {
            HStack(spacing: 3) {
                Circle().fill(color).frame(width: 5, height: 5)
                Text("\(value)")
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Palette.dim)
            }
            .fixedSize()
            .help("\(value) \(help)")
        }
    }
}

/// How many tasks are done: a bar and "2/5".
struct TaskMeter: View {
    var done: Int
    var total: Int
    var color: Color

    var body: some View {
        HStack(spacing: 6) {
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12))
                Capsule().fill(done == total ? Palette.done : color)
                    .frame(width: 30 * CGFloat(done) / CGFloat(max(total, 1)))
            }
            .frame(width: 30, height: 3)
            Text("\(done)/\(total)")
                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Palette.faint)
        }
        .fixedSize()
        .help(L("Сделано задач: \(done) из \(total)", "Tasks done: \(done) of \(total)"))
    }
}

/// A row with an input field. The panel never has more than one.
struct EditRow: View {
    @ObservedObject var model: IslandModel
    var placeholder: String
    var small = false
    var lead: AnyView

    var body: some View {
        HStack(spacing: 8) {
            lead.frame(width: 15, height: 22)
            PanelTextField(
                text: $model.draft, placeholder: placeholder, fontSize: small ? 12 : 13,
                bold: !small, onCommit: { model.commitEdit() }, onCancel: { model.endEdit() }
            )
            .frame(height: 20)
            Text("Enter")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Palette.faint)
                .padding(.horizontal, 5)
                .frame(height: 16)
                .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Palette.raised))
        }
        .padding(.horizontal, 8)
        .frame(minHeight: small ? 30 : 34)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.10)))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.white.opacity(0.28), lineWidth: 1))
        .padding(.vertical, 2)
    }
}

/// An AppKit text field: in a window that does not activate the app it is easier to control directly.
/// Enter saves, Esc cancels, focus is set automatically.
struct PanelTextField: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var fontSize: CGFloat = 13
    var bold = false
    var onCommit: () -> Void
    var onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField()
        let font = NSFont.systemFont(ofSize: fontSize, weight: bold ? .semibold : .regular)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = font
        field.textColor = .white
        field.placeholderAttributedString = NSAttributedString(
            string: placeholder,
            attributes: [.foregroundColor: NSColor.white.withAlphaComponent(0.34), .font: font]
        )
        field.lineBreakMode = .byTruncatingHead
        field.cell?.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.delegate = context.coordinator
        field.stringValue = text
        context.coordinator.focus(field, tries: 8)
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text {
            field.stringValue = text
            // The field is being edited: its text lives in the field editor, so update that too.
            if let editor = field.currentEditor(), editor.string != text { editor.string = text }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: PanelTextField

        init(_ parent: PanelTextField) { self.parent = parent }

        func controlTextDidChange(_ note: Notification) {
            guard let field = note.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.insertNewline(_:)):
                parent.text = textView.string
                parent.onCommit()
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                parent.onCancel()
                return true
            case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertBacktab(_:)):
                return true   // Tab does not move focus away from the only field
            default:
                return false
            }
        }

        /// Puts the cursor into the field. The window takes the keyboard at the same moment, so try a few times.
        func focus(_ field: NSTextField, tries: Int) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self, weak field] in
                guard let self, let field else { return }
                if let window = field.window, window.isKeyWindow {
                    if field.currentEditor() == nil { window.makeFirstResponder(field) }
                    if let editor = field.currentEditor() as? NSTextView {
                        editor.insertionPointColor = .white
                        editor.selectedRange = NSRange(location: editor.string.utf16.count, length: 0)
                        return
                    }
                }
                if tries > 0 { self.focus(field, tries: tries - 1) }
            }
        }
    }
}
