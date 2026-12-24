import SwiftUI
import PultCore

// The open panel: focus, tabs, list of sessions, bottom row.

struct ExpandedView: View {
    @ObservedObject var model: IslandModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let w = model.warnings.first {
                WarningLine(text: w).padding(.bottom, 6)
            }
            if let f = model.goalFocus {
                GoalFocusBar(model: model, focus: f).padding(.bottom, 8)
            }
            if let f = model.listBoard.focus {
                FocusCard(model: model, session: f).padding(.bottom, 8)
            }
            TabBar(model: model)
                .padding(.bottom, 6)
            Rectangle().fill(Palette.hairline).frame(height: 1)

            Group {
                if model.tab == .summary {
                    SummaryView(model: model)
                } else if model.tab == .goals {
                    GoalsView(model: model)
                } else {
                    SessionList(model: model)
                }
            }
            .padding(.top, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            Rectangle().fill(Palette.hairline).frame(height: 1)
            FooterBar(model: model)
                .padding(.top, 7)
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .padding(.bottom, 10)
        .overlay(alignment: .bottom) {
            if let t = model.toast {
                ToastView(text: t, actionTitle: model.toastActionTitle) { model.runToastAction() }
                    .padding(.bottom, 48)
                    .transition(.opacity)
            }
        }
        .animation(model.reduceMotion ? nil : .easeOut(duration: 0.14), value: model.toast)
    }
}

struct WarningLine: View {
    var text: String
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10))
            Text(L("Данные могут быть неполными: \(text)", "Data may be incomplete: \(text)")).font(.system(size: 11)).lineLimit(2)
        }
        .foregroundStyle(Palette.star)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
    }
}

/// The pinned session: just one, always on top. The word "focus" is reserved for goal focus.
struct FocusCard: View {
    @ObservedObject var model: IslandModel
    let session: SessionInfo
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "pin.fill")
                .font(.system(size: 11))
                .foregroundStyle(Palette.star)
                .frame(width: 15)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(L("Закреплена", "Pinned"))
                        .font(.system(size: 10, weight: .semibold))
                        .textCase(.uppercase)
                        .kerning(0.4)
                        .foregroundStyle(Palette.star.opacity(0.85))
                    HStack(spacing: 4) {
                        Circle().fill(session.state.color).frame(width: 5, height: 5)
                        Text(session.state.label)
                            .font(.system(size: 10.5))
                            .foregroundStyle(Palette.dim)
                    }
                }
                Text(session.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                if let t = session.text, session.state != .working {
                    Text(t)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.dim)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            IconButton(symbol: "xmark", help: L("Открепить", "Unpin")) { model.setFocus(session) }
        }
        .padding(.vertical, 8)
        .padding(.leading, 9)
        .padding(.trailing, 6)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(hovering ? Color.white.opacity(0.11) : Palette.raised)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Palette.star.opacity(0.22), lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture { model.open(session) }
        .background(HoverReader { hovering = $0 })
        .help(L("Закреплённая сессия. Клик открывает её", "Pinned session. Click to open it"))
    }
}

struct TabBar: View {
    @ObservedObject var model: IslandModel
    @Namespace private var pick

    var body: some View {
        HStack(spacing: 1) {
            ForEach(PanelTab.sessionTabs, id: \.self) { tab in
                TabChip(title: tab.title, symbol: nil, count: model.count(in: tab), color: tab.color,
                        selected: model.tab == tab, namespace: pick) { model.select(tab) }
                    .help(tab.hint)
            }
            Spacer(minLength: 2)
            // Goals stand apart on the right: they are a list of their own, not a session state.
            TabChip(title: PanelTab.goals.title, symbol: "target", count: model.count(in: .goals),
                    color: Palette.dim, selected: model.tab == .goals, namespace: pick) { model.select(.goals) }
                .help(PanelTab.goals.hint)
        }
        .animation(model.reduceMotion ? nil : .easeOut(duration: 0.14), value: model.tab)
    }
}

struct TabChip: View {
    var title: String
    var symbol: String?
    var count: Int
    var color: Color
    var selected: Bool
    var namespace: Namespace.ID
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(selected ? Palette.ink : Palette.dim)
                }
                Text(title)
                    .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                    .foregroundStyle(selected || hovering ? Palette.ink : Palette.dim)
                Text("\(count)")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(count == 0 ? Palette.ghost : color)
            }
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background {
                if selected {
                    Capsule().fill(Palette.picked)
                        .overlay(Capsule().strokeBorder(Palette.rim, lineWidth: 0.75))
                        .matchedGeometryEffect(id: "pick", in: namespace)
                } else if hovering {
                    Capsule().fill(Palette.raised)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .background(HoverReader { hovering = $0 })
    }
}

struct SessionList: View {
    @ObservedObject var model: IslandModel

    var body: some View {
        let all = model.currentList
        let shown = model.visibleList

        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(model.tab.hint).lineLimit(1)
                Spacer(minLength: 4)
                if model.keyboardMode {
                    Text("1-9 · ↑↓ · ←→ · Esc")
                        .lineLimit(1)
                        .fixedSize()
                        .help(L("Цифра открывает строку, стрелки вверх и вниз выбирают, Enter открывает выбранную, влево и вправо листают вкладки, Backspace прячет выбранную, Esc сворачивает", "A digit opens a row, up and down select, Enter opens the selected one, left and right switch tabs, Backspace hides the selected one, Esc closes"))
                }
            }
            .font(.system(size: 10.5))
            .foregroundStyle(Palette.faint)
            .padding(.horizontal, 8)
            .frame(height: 16)

            if all.isEmpty {
                EmptyState(symbol: model.tab.emptySymbol, text: model.tab.empty)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: model.showAll) {
                        VStack(alignment: .leading, spacing: 1) {
                            ForEach(Array(shown.enumerated()), id: \.element.id) { index, s in
                                SessionRow(model: model, session: s, textLines: model.tab == .waiting ? 2 : 1,
                                           index: index, selected: model.selection == index)
                                    .id(s.id)
                            }
                            if all.count > shown.count {
                                MoreRow(title: L("Показать ещё \(all.count - shown.count)", "Show \(all.count - shown.count) more")) { model.showAll = true }
                            }
                        }
                    }
                    .onChange(of: model.selection) { _, picked in
                        let rows = model.visibleList
                        if let picked, rows.indices.contains(picked) {
                            proxy.scrollTo(rows[picked].id, anchor: .center)
                        }
                    }
                }
                // While the mouse is choosing a row, the list is not rebuilt under the hand.
                .background(HoverReader(onMove: { model.listMoved() }) { model.listHover = $0 })
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

struct MoreRow: View {
    var title: String
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                Text(title).font(.system(size: 11.5, weight: .medium))
            }
            .foregroundStyle(hovering ? Palette.ink : Palette.dim)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hovering ? Palette.hover : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(HoverReader { hovering = $0 })
    }
}

struct SessionRow: View {
    @ObservedObject var model: IslandModel
    let session: SessionInfo
    var textLines = 2
    var index: Int?
    var selected = false
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            // The row number is visible only while the panel listens to the keyboard.
            if model.keyboardMode, let index, index < 9 {
                Text("\(index + 1)")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Palette.faint)
                    .frame(width: 9, height: 17)
            }
            StateGlyph(session: session).padding(.top, 1)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(session.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .layoutPriority(2)
                    if let g = model.goal(of: session) {
                        GoalChip(name: g, color: model.goalColor(g)).layoutPriority(1)
                    }
                    if let tag = model.placeTag(for: session) {
                        Text(tag)
                            .font(.system(size: 10.5))
                            .foregroundStyle(Palette.faint)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Text(TextTools.age(since: session.since ?? session.lastActivity, now: model.now))
                        .font(.system(size: 10.5))
                        .monospacedDigit()
                        .foregroundStyle(Palette.faint)
                        .fixedSize()
                        .padding(.trailing, 3)
                        .layoutPriority(3)
                }
                .clearTrailing(92, when: hovering)
                if let text = session.text {
                    Text(text)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.dim)
                        .lineLimit(textLines)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.trailing, 6)
                }
            }
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 8)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(selected ? Palette.picked : (hovering ? Palette.hover : Color.clear))
        )
        .contentShape(Rectangle())
        .onTapGesture { model.open(session) }
        // Buttons lie over the right edge of the row: the text under them does not move.
        .overlay(alignment: .topTrailing) {
            if hovering {
                HoverActions {
                    IconButton(symbol: model.overlay.focusId == session.id ? "pin.fill" : "pin",
                               help: L("Закрепить сверху", "Pin to top")) { model.setFocus(session) }
                    IconButton(symbol: "clock", help: L("Потом: спрятать до завтра, 9:00", "Later: hide until tomorrow, 9:00")) {
                        model.laterTillMorning(session)
                    }
                    IconButton(symbol: "checkmark", help: L("Закрыто: убрать из пульта", "Done: remove from Pult")) { model.close(session) }
                    RowMenu(model: model, session: session)
                }
                .padding(.top, 5)
            }
        }
        .background(HoverReader { hovering = $0 })
        .contextMenu { RowActions(model: model, session: session) }
    }
}

/// Row buttons that appear on hover. They have no backing: `clearTrailing` fades the text under them.
struct HoverActions<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 0) { content }.padding(.trailing, 5)
    }
}

/// All actions on a row. The same ones are in the "…" menu and on right click.
struct RowActions: View {
    @ObservedObject var model: IslandModel
    let session: SessionInfo

    var body: some View {
        Button(L("Открыть", "Open")) { model.open(session) }
        Button(model.overlay.focusId == session.id ? L("Открепить", "Unpin") : L("Закрепить сверху", "Pin to top")) { model.setFocus(session) }
        Menu(L("Потом", "Later")) {
            let options = IslandModel.laterOptions()
            ForEach(options.indices, id: \.self) { i in
                Button(options[i].0) { model.later(session, until: options[i].1) }
            }
        }
        Button(L("Закрыто", "Done")) { model.close(session) }
        Menu(L("Цель", "Goal")) {
            let current = model.goal(of: session)
            // Done goals are not offered, except the one already set on the session.
            ForEach(model.overlay.goals.filter { !model.overlay.isGoalDone($0) || $0 == current }, id: \.self) { g in
                Button((current == g ? "✓ " : "") + g) { model.setGoal(session, g) }
            }
            Divider()
            Button(L("Без цели", "No goal")) { model.setGoal(session, nil) }
        }
    }
}

struct RowMenu: View {
    @ObservedObject var model: IslandModel
    let session: SessionInfo

    var body: some View {
        Menu {
            RowActions(model: model, session: session)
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
        .help(L("Потом на другой срок, цель", "Hide for another time, set a goal"))
    }
}

struct FooterBar: View {
    @ObservedObject var model: IslandModel

    var body: some View {
        HStack(spacing: 6) {
            Button { model.toggleSummary() } label: {
                PillLabel(symbol: "list.bullet.rectangle", title: PanelTab.summary.title, strong: model.tab == .summary)
            }
            .buttonStyle(.plain)
            .fixedSize()
            .help(L("Что по статусам: всё главное на одной странице", "Where everything stands, on one page"))

            Menu {
                if model.goalFocus != nil {
                    Button(L("Закончить фокус", "End focus")) { model.stopGoalFocus() }
                    Divider()
                }
                ForEach(model.overlay.openGoals, id: \.self) { g in
                    Menu(g) { FocusMinutes(model: model, goal: g) }
                }
                if model.overlay.openGoals.isEmpty { Text(L("Сначала добавь цель на вкладке «Цели»", "Add a goal on the Goals tab first")) }
            } label: {
                PillLabel(symbol: "timer", title: focusTitle, strong: model.goalFocus != nil)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(L("Держать одну цель 25 или 50 минут", "Hold one goal for 25 or 50 minutes"))

            Menu {
                Button(L("Тихо 25 минут", "Quiet for 25 minutes")) { model.setQuiet(minutes: 25) }
                Button(L("Тихо 50 минут", "Quiet for 50 minutes")) { model.setQuiet(minutes: 50) }
                if model.isQuiet {
                    Divider()
                    Button(L("Выключить тихий режим", "Turn quiet mode off")) { model.setQuiet(minutes: nil) }
                }
            } label: {
                PillLabel(symbol: model.isQuiet ? "moon.fill" : "moon", title: quietTitle, strong: model.isQuiet)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(L("Тихий режим: события не всплывают, меняются только счётчики", "Quiet mode: nothing pops up, only the counters change"))

            if model.hiddenCount > 0 {
                Menu {
                    Button(L("Вернуть все спрятанные", "Bring back everything hidden")) { model.restoreHidden() }
                } label: {
                    PillLabel(symbol: "eye.slash", title: L("Спрятано \(model.hiddenCount)", "\(model.hiddenCount) hidden"))
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .help(L("Сессии с пометками «потом» и «закрыто»", "Sessions marked “later” and “done”"))
            }

            Spacer(minLength: 4)

            // The hint gives way when the pills on the left are long.
            ViewThatFits(in: .horizontal) {
                Text(model.keyboardMode ? L("закреплена · Esc свернёт", "pinned · Esc closes") : L("⌥⇧S закрепит", "⌥⇧S to pin"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(Palette.ghost)
                    .lineLimit(1)
                    .fixedSize()
                Color.clear.frame(width: 0, height: 1)
            }

            Menu {
                Button(L("Карта по целям в окне", "Goal map in a window")) { model.onOpenMap?() }
                Divider()
                Menu(L("Порог «ждут»: \(model.overlay.waitingLimit)", "“Waiting” limit: \(model.overlay.waitingLimit)")) {
                    ForEach([3, 5, 8, 12, 20], id: \.self) { n in
                        Button(L("больше \(n)", "more than \(n)")) { model.mutate { $0.waitingLimit = n } }
                    }
                }
                Menu(L("Порог «работают»: \(model.overlay.workingLimit)", "“Running” limit: \(model.overlay.workingLimit)")) {
                    ForEach([2, 4, 6, 8], id: \.self) { n in
                        Button(L("больше \(n)", "more than \(n)")) { model.mutate { $0.workingLimit = n } }
                    }
                }
                Toggle(L("Прозрачное стекло", "Glass panel"), isOn: Binding(
                    get: { model.overlay.glass },
                    set: { on in model.mutate { $0.glass = on } }
                ))
                Toggle(L("Раскрывать при наведении", "Open on hover"), isOn: Binding(
                    get: { model.overlay.hoverExpand },
                    set: { on in model.mutate { $0.hoverExpand = on } }
                ))
                Menu("Язык / Language") {
                    ForEach([(Lang.auto, L("Как в системе", "System")), (.ru, "Русский"), (.en, "English")], id: \.0) { lang, title in
                        Button((model.overlay.language == lang ? "✓ " : "") + title) { model.mutate { $0.language = lang } }
                    }
                }
                Divider()
                Button(L("Выйти из пульта", "Quit Pult")) { model.onQuit?() }
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.dim)
                    .frame(width: 26, height: 24)
                    .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(L("Карта, пороги, наведение, выход", "Map, limits, hover, quit"))
        }
        .frame(height: 24)
    }

    private var focusTitle: String {
        guard let f = model.goalFocus else { return L("Фокус", "Focus") }
        return TextTools.duration(f.left(now: model.now))
    }

    private var quietTitle: String {
        guard model.isQuiet, let until = model.overlay.quietUntil else { return L("Тихо", "Quiet") }
        return L("Тихо до \(IslandModel.clock.string(from: until))", "Quiet until \(IslandModel.clock.string(from: until))")
    }
}
