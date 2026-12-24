import SwiftUI
import PultCore

/// Сводка «что по статусам»: одна страница по целям. Клик по строке открывает сессию.
struct SummaryView: View {
    @ObservedObject var model: IslandModel

    var body: some View {
        let sum = model.summary()
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                SummaryCount(value: sum.waiting, title: L("ждут", "waiting"), color: Palette.wait)
                SummaryCount(value: sum.tails, title: TextTools.plural(sum.tails, L("хвост", "loose end"), L("хвоста", "loose ends"), L("хвостов", "loose ends")), color: Palette.tail)
                SummaryCount(value: sum.working, title: L("идут", "running"), color: Palette.work)
                SummaryCount(value: sum.unseen, title: L("не смотрел", "unread"), color: Palette.done)
                Text(sum.doneToday == 0 ? "" : L("закончено сегодня \(sum.doneToday)", "finished today \(sum.doneToday)"))
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.faint)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button { model.copySummary() } label: {
                    PillLabel(symbol: "doc.on.doc", title: L("Копировать", "Copy"))
                }
                .buttonStyle(.plain)
                .fixedSize()
                .help(L("Та же сводка текстом в буфер обмена", "Copy this summary as text"))
            }
            .padding(.leading, 8)
            .frame(height: 24)

            if sum.groups.isEmpty {
                EmptyState(symbol: "checkmark.circle", text: L("Всё спокойно: никто не ждёт и ничего не идёт.", "All quiet: nothing is waiting or running."))
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 9) {
                        ForEach(sum.groups) { group in SummaryGroupView(model: model, group: group) }
                    }
                    .padding(.bottom, 6)
                }
                .background(HoverReader(onMove: { model.listMoved() }) { model.listHover = $0 })
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

private struct SummaryCount: View {
    var value: Int
    var title: String
    var color: Color

    var body: some View {
        HStack(spacing: 4) {
            Text("\(value)")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(value == 0 ? Palette.faint : color)
            Text(title).font(.system(size: 11)).foregroundStyle(Palette.dim)
        }
        .lineLimit(1)
        .fixedSize()
    }
}

private struct SummaryGroupView: View {
    @ObservedObject var model: IslandModel
    let group: StatusSummary.Group

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 6) {
                Circle().fill(group.goal.map(model.goalColor) ?? Palette.calm).frame(width: 7, height: 7).frame(width: 15)
                Text(group.goal ?? Overlay.noGoal)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(group.goal == nil ? Palette.dim : Palette.ink)
                if group.seconds >= 60 {
                    Text(TextTools.duration(group.seconds))
                        .font(.system(size: 10.5)).monospacedDigit().foregroundStyle(Palette.faint)
                }
                Spacer(minLength: 4)
                if group.more > 0 {
                    Text(L("и ещё \(group.more)", "\(group.more) more")).font(.system(size: 10.5)).foregroundStyle(Palette.faint)
                }
            }
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(height: 20)
            ForEach(group.lines) { SummaryLine(model: model, session: $0) }
        }
    }
}

private struct SummaryLine: View {
    @ObservedObject var model: IslandModel
    let session: SessionInfo
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 6) {
            Text(StatusSummary.word(session.state))
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(session.state.color)
                .frame(width: L("ответь", "answer") == "ответь" ? 44 : 58, alignment: .leading)
            Text(session.title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Palette.ink)
                .layoutPriority(1)
            if let text = session.text {
                Text(text).font(.system(size: 11.5)).foregroundStyle(Palette.dim)
            }
            Spacer(minLength: 4)
            Text(TextTools.age(since: session.since ?? session.lastActivity, now: model.now))
                .font(.system(size: 10.5)).monospacedDigit().foregroundStyle(Palette.faint).fixedSize()
        }
        .lineLimit(1)
        .padding(.leading, 29)
        .padding(.trailing, 8)
        .frame(height: 24)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(hovering ? Palette.hover : Color.clear))
        .contentShape(Rectangle())
        .onTapGesture { model.open(session) }
        .background(HoverReader { hovering = $0 })
        .help(session.text ?? session.title)
    }
}

/// Полоска фокуса по цели: что держим и сколько осталось.
struct GoalFocusBar: View {
    @ObservedObject var model: IslandModel
    let focus: GoalFocus

    var body: some View {
        let color = model.goalColor(focus.goal)
        let onGoal = model.timeLog.onGoal(in: focus)
        HStack(spacing: 8) {
            Image(systemName: "timer").font(.system(size: 12, weight: .semibold)).foregroundStyle(color).frame(width: 15)
            Text(L("Фокус: ", "Focus: ") + focus.goal)
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink).lineLimit(1)
            Spacer(minLength: 6)
            if onGoal >= 60 {
                Text(L("в деле \(TextTools.duration(onGoal))", "\(TextTools.duration(onGoal)) on goal"))
                    .font(.system(size: 11)).foregroundStyle(Palette.faint).lineLimit(1).fixedSize()
                    .help(IslandModel.timeHint)
            }
            Text(L("осталось \(TextTools.duration(focus.left(now: model.now)))", "\(TextTools.duration(focus.left(now: model.now))) left"))
                .font(.system(size: 11.5, weight: .medium)).monospacedDigit().foregroundStyle(Palette.dim).lineLimit(1).fixedSize()
            IconButton(symbol: "xmark", help: L("Закончить фокус", "End focus")) { model.stopGoalFocus() }
        }
        .padding(.leading, 9)
        .padding(.trailing, 6)
        .frame(height: 34)
        .background {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Palette.raised
                    color.opacity(0.24).frame(width: g.size.width * focus.progress(now: model.now))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(color.opacity(0.38), lineWidth: 1))
    }
}

/// Пункты «25 минут» и «50 минут» для одной цели.
struct FocusMinutes: View {
    @ObservedObject var model: IslandModel
    let goal: String

    var body: some View {
        ForEach([25, 50], id: \.self) { m in
            Button(L("\(m) минут", "\(m) minutes")) { model.startGoalFocus(goal, minutes: m) }
        }
    }
}
